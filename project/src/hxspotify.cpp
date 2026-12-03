#include "hxspotify.h"

#include <cstdint>
#include <cstring>
#include <cstdio>
#include <string>

#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <bcrypt.h>
typedef SOCKET hxs_socket;
#define HXS_INVALID INVALID_SOCKET
#define hxs_close closesocket
#else
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>
typedef int hxs_socket;
#define HXS_INVALID (-1)
#define hxs_close close
#endif

#if defined(__APPLE__)
#include <stdlib.h>
#endif

namespace
{
	std::string lastRandom;
	std::string lastChallenge;
	std::string lastEncoded;
	std::string requestPath;
	hxs_socket listener = HXS_INVALID;
	hxs_socket client = HXS_INVALID;
	std::string clientBuffer;
	int listeningPort = 0;
#if defined(_WIN32)
	bool winsockReady = false;
#endif

	bool fillRandom(unsigned char* out, size_t length)
	{
#if defined(_WIN32)
		return BCryptGenRandom(nullptr, out, (ULONG)length, BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0;
#elif defined(__APPLE__)
		arc4random_buf(out, length);
		return true;
#else
		FILE* file = std::fopen("/dev/urandom", "rb");
		if (!file)
			return false;
		size_t read = std::fread(out, 1, length, file);
		std::fclose(file);
		return read == length;
#endif
	}

	struct Sha256
	{
		uint32_t state[8];
		uint64_t bits;
		unsigned char buffer[64];
		size_t used;

		static uint32_t rotr(uint32_t value, int count)
		{
			return (value >> count) | (value << (32 - count));
		}

		Sha256()
		{
			static const uint32_t initial[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
			std::memcpy(state, initial, sizeof(state));
			bits = 0;
			used = 0;
		}

		void block(const unsigned char* data)
		{
			static const uint32_t k[64] = {
				0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
				0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
				0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
				0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
				0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
				0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
				0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
				0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};
			uint32_t w[64];
			for (int i = 0; i < 16; i++)
				w[i] = ((uint32_t)data[i * 4] << 24) | ((uint32_t)data[i * 4 + 1] << 16) | ((uint32_t)data[i * 4 + 2] << 8) | (uint32_t)data[i * 4 + 3];
			for (int i = 16; i < 64; i++)
			{
				uint32_t s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
				uint32_t s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
				w[i] = w[i - 16] + s0 + w[i - 7] + s1;
			}
			uint32_t a = state[0], b = state[1], c = state[2], d = state[3], e = state[4], f = state[5], g = state[6], h = state[7];
			for (int i = 0; i < 64; i++)
			{
				uint32_t s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
				uint32_t ch = (e & f) ^ (~e & g);
				uint32_t t1 = h + s1 + ch + k[i] + w[i];
				uint32_t s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
				uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
				uint32_t t2 = s0 + maj;
				h = g;
				g = f;
				f = e;
				e = d + t1;
				d = c;
				c = b;
				b = a;
				a = t1 + t2;
			}
			state[0] += a;
			state[1] += b;
			state[2] += c;
			state[3] += d;
			state[4] += e;
			state[5] += f;
			state[6] += g;
			state[7] += h;
		}

		void update(const unsigned char* data, size_t length)
		{
			bits += (uint64_t)length * 8;
			while (length > 0)
			{
				size_t take = 64 - used;
				if (take > length)
					take = length;
				std::memcpy(buffer + used, data, take);
				used += take;
				data += take;
				length -= take;
				if (used == 64)
				{
					block(buffer);
					used = 0;
				}
			}
		}

		void finish(unsigned char out[32])
		{
			uint64_t totalBits = bits;
			unsigned char pad = 0x80;
			update(&pad, 1);
			unsigned char zero = 0;
			while (used != 56)
				update(&zero, 1);
			unsigned char length[8];
			for (int i = 0; i < 8; i++)
				length[i] = (unsigned char)(totalBits >> (56 - i * 8));
			update(length, 8);
			for (int i = 0; i < 8; i++)
			{
				out[i * 4] = (unsigned char)(state[i] >> 24);
				out[i * 4 + 1] = (unsigned char)(state[i] >> 16);
				out[i * 4 + 2] = (unsigned char)(state[i] >> 8);
				out[i * 4 + 3] = (unsigned char)state[i];
			}
		}
	};

	std::string base64Url(const unsigned char* data, size_t length)
	{
		static const char* table = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
		std::string result;
		size_t i = 0;
		while (i + 2 < length)
		{
			uint32_t value = ((uint32_t)data[i] << 16) | ((uint32_t)data[i + 1] << 8) | data[i + 2];
			result += table[(value >> 18) & 63];
			result += table[(value >> 12) & 63];
			result += table[(value >> 6) & 63];
			result += table[value & 63];
			i += 3;
		}
		if (i + 1 == length)
		{
			uint32_t value = (uint32_t)data[i] << 16;
			result += table[(value >> 18) & 63];
			result += table[(value >> 12) & 63];
		}
		else if (i + 2 == length)
		{
			uint32_t value = ((uint32_t)data[i] << 16) | ((uint32_t)data[i + 1] << 8);
			result += table[(value >> 18) & 63];
			result += table[(value >> 12) & 63];
			result += table[(value >> 6) & 63];
		}
		return result;
	}

	bool ensureNetwork()
	{
#if defined(_WIN32)
		if (!winsockReady)
		{
			WSADATA data;
			if (WSAStartup(MAKEWORD(2, 2), &data) != 0)
				return false;
			winsockReady = true;
		}
#endif
		return true;
	}

	bool setNonBlocking(hxs_socket socket)
	{
#if defined(_WIN32)
		u_long mode = 1;
		return ioctlsocket(socket, FIONBIO, &mode) == 0;
#else
		int flags = fcntl(socket, F_GETFL, 0);
		return flags >= 0 && fcntl(socket, F_SETFL, flags | O_NONBLOCK) == 0;
#endif
	}

	void closeClient()
	{
		if (client != HXS_INVALID)
		{
			hxs_close(client);
			client = HXS_INVALID;
		}
		clientBuffer.clear();
	}

	void sendAll(hxs_socket socket, const std::string& data)
	{
		size_t sent = 0;
		int attempts = 0;
		while (sent < data.size() && attempts < 2000)
		{
			int result = (int)send(socket, data.c_str() + sent, (int)(data.size() - sent), 0);
			if (result > 0)
			{
				sent += (size_t)result;
				continue;
			}
			attempts++;
#if defined(_WIN32)
			Sleep(1);
#else
			usleep(1000);
#endif
		}
	}
}

namespace hxspotify
{
	const char* randomString(int length)
	{
		static const char* alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~";
		if (length < 1)
			length = 1;
		lastRandom.clear();
		unsigned char bytes[64];
		while ((int)lastRandom.size() < length)
		{
			if (!fillRandom(bytes, sizeof(bytes)))
			{
				lastRandom.clear();
				return lastRandom.c_str();
			}
			for (size_t i = 0; i < sizeof(bytes) && (int)lastRandom.size() < length; i++)
			{
				if (bytes[i] < 198)
					lastRandom += alphabet[bytes[i] % 66];
			}
		}
		return lastRandom.c_str();
	}

	const char* sha256Base64Url(const char* input)
	{
		Sha256 hash;
		if (input)
			hash.update((const unsigned char*)input, std::strlen(input));
		unsigned char digest[32];
		hash.finish(digest);
		lastChallenge = base64Url(digest, 32);
		return lastChallenge.c_str();
	}

	const char* urlEncode(const char* input)
	{
		static const char* hex = "0123456789ABCDEF";
		lastEncoded.clear();
		if (!input)
			return lastEncoded.c_str();
		for (const unsigned char* c = (const unsigned char*)input; *c; c++)
		{
			if ((*c >= 'A' && *c <= 'Z') || (*c >= 'a' && *c <= 'z') || (*c >= '0' && *c <= '9') || *c == '-' || *c == '.' || *c == '_' || *c == '~')
			{
				lastEncoded += (char)*c;
			}
			else
			{
				lastEncoded += '%';
				lastEncoded += hex[*c >> 4];
				lastEncoded += hex[*c & 15];
			}
		}
		return lastEncoded.c_str();
	}

	bool serverStart(int port)
	{
		serverStop();
		if (!ensureNetwork())
			return false;
		listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
		if (listener == HXS_INVALID)
			return false;
		int reuse = 1;
		setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, (const char*)&reuse, sizeof(reuse));
		sockaddr_in address;
		std::memset(&address, 0, sizeof(address));
		address.sin_family = AF_INET;
		address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
		address.sin_port = htons((unsigned short)port);
		if (bind(listener, (sockaddr*)&address, sizeof(address)) != 0 || listen(listener, 4) != 0 || !setNonBlocking(listener))
		{
			hxs_close(listener);
			listener = HXS_INVALID;
			return false;
		}
		listeningPort = port;
		requestPath.clear();
		return true;
	}

	int serverPoll()
	{
		if (listener == HXS_INVALID)
			return -1;
		if (client == HXS_INVALID)
		{
			hxs_socket accepted = accept(listener, nullptr, nullptr);
			if (accepted == HXS_INVALID)
				return 0;
			setNonBlocking(accepted);
			client = accepted;
			clientBuffer.clear();
		}
		char chunk[1024];
		while (true)
		{
			int received = (int)recv(client, chunk, sizeof(chunk), 0);
			if (received > 0)
			{
				clientBuffer.append(chunk, (size_t)received);
				if (clientBuffer.size() > 16384)
				{
					closeClient();
					return 0;
				}
				continue;
			}
			if (received == 0)
			{
				closeClient();
				return 0;
			}
			break;
		}
		size_t lineEnd = clientBuffer.find("\r\n");
		if (lineEnd == std::string::npos || clientBuffer.find("\r\n\r\n") == std::string::npos)
			return 0;
		std::string line = clientBuffer.substr(0, lineEnd);
		size_t first = line.find(' ');
		size_t second = first == std::string::npos ? std::string::npos : line.find(' ', first + 1);
		if (first == std::string::npos || second == std::string::npos || line.compare(0, first, "GET") != 0)
		{
			serverRespond("");
			return 0;
		}
		requestPath = line.substr(first + 1, second - first - 1);
		return 1;
	}

	const char* serverRequestPath()
	{
		return requestPath.c_str();
	}

	void serverRespond(const char* html)
	{
		if (client == HXS_INVALID)
			return;
		std::string body = html ? html : "";
		std::string response = "HTTP/1.1 " + std::string(body.empty() ? "404 Not Found" : "200 OK") + "\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: " + std::to_string(body.size()) + "\r\n\r\n" + body;
		sendAll(client, response);
		closeClient();
	}

	void serverStop()
	{
		closeClient();
		if (listener != HXS_INVALID)
		{
			hxs_close(listener);
			listener = HXS_INVALID;
		}
		listeningPort = 0;
	}

	bool serverRunning()
	{
		return listener != HXS_INVALID;
	}

	int serverPort()
	{
		return listeningPort;
	}
}
