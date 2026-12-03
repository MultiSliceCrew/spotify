#pragma once

namespace hxspotify
{
	const char* randomString(int length);
	const char* sha256Base64Url(const char* input);
	const char* urlEncode(const char* input);

	bool serverStart(int port);
	int serverPoll();
	const char* serverRequestPath();
	void serverRespond(const char* html);
	void serverStop();
	bool serverRunning();
	int serverPort();
}
