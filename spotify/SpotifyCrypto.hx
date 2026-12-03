package spotify;

import haxe.io.Bytes;

class SpotifyCrypto
{
	static final ALPHABET:String = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

	public static function randomString(length:Int):String
	{
		#if cpp
		final native:String = SpotifyNative.randomString(length).toString();
		if (native.length == length)
			return native;
		#end
		final buf:StringBuf = new StringBuf();
		for (_ in 0...length)
			buf.add(ALPHABET.charAt(Std.random(ALPHABET.length)));
		return buf.toString();
	}

	public static function codeChallenge(verifier:String):String
	{
		#if cpp
		return SpotifyNative.sha256Base64Url(verifier).toString();
		#else
		return base64Url(haxe.crypto.Sha256.make(Bytes.ofString(verifier)));
		#end
	}

	public static function urlEncode(value:String):String
	{
		#if cpp
		return SpotifyNative.urlEncode(value).toString();
		#else
		return StringTools.urlEncode(value);
		#end
	}

	public static function base64Url(bytes:Bytes):String
	{
		var text:String = haxe.crypto.Base64.encode(bytes, false);
		text = StringTools.replace(text, '+', '-');
		return StringTools.replace(text, '/', '_');
	}

	public static function form(values:Array<{name:String, value:String}>):String
	{
		return [for (entry in values) urlEncode(entry.name) + '=' + urlEncode(entry.value)].join('&');
	}

	public static function query(path:String):Map<String, String>
	{
		final result:Map<String, String> = [];
		final mark:Int = path.indexOf('?');
		if (mark < 0)
			return result;
		for (pair in path.substr(mark + 1).split('&'))
		{
			if (pair.length == 0)
				continue;
			final equals:Int = pair.indexOf('=');
			final key:String = equals < 0 ? pair : pair.substr(0, equals);
			final value:String = equals < 0 ? '' : pair.substr(equals + 1);
			result.set(decode(key), decode(value));
		}
		return result;
	}

	static function decode(value:String):String
	{
		final decoded:Null<String> = StringTools.urlDecode(StringTools.replace(value, '+', ' '));
		return decoded == null ? value : decoded;
	}
}
