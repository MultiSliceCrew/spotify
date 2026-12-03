package spotify;

import haxe.io.Bytes;

typedef SpotifyResponse =
{
	var status:Int;
	var bytes:Null<Bytes>;
	var error:Null<String>;
}

class SpotifyHttp
{
	public static var timeout:Int = 15000;
	public static var userAgent:String = 'haxe-spotify';

	public static function request(method:String, url:String, headers:Map<String, String>, body:Null<String>, contentType:Null<String>,
			callback:SpotifyResponse->Void):Void
	{
		#if lime
		final request:lime.net.HTTPRequest<Bytes> = new lime.net.HTTPRequest<Bytes>(url);
		request.method = method;
		request.timeout = timeout;
		request.userAgent = userAgent;
		for (name => value in headers)
			request.headers.push(new lime.net.HTTPRequestHeader(name, value));
		if (contentType != null)
			request.contentType = contentType;
		if (body != null)
			request.data = Bytes.ofString(body);
		else if (method == 'PUT' || method == 'POST')
			request.data = Bytes.alloc(0);
		request.load().onComplete(function(bytes:Bytes)
		{
			callback({status: request.responseStatus, bytes: bytes, error: null});
		}).onError(function(error:Dynamic)
		{
			final data:Dynamic = error == null ? null : Reflect.field(error, 'responseData');
			callback({
				status: request.responseStatus,
				bytes: Std.isOfType(data, Bytes) ? data : null,
				error: Std.string(error == null ? 'error' : Reflect.field(error, 'error') ?? error)
			});
		});
		#elseif sys
		final http:haxe.Http = new haxe.Http(url);
		var status:Int = 0;
		final output:haxe.io.BytesOutput = new haxe.io.BytesOutput();
		for (name => value in headers)
			http.setHeader(name, value);
		http.setHeader('User-Agent', userAgent);
		if (contentType != null)
			http.setHeader('Content-Type', contentType);
		if (body != null)
			http.setPostData(body);
		http.onStatus = value -> status = value;
		var failure:Null<String> = null;
		http.onError = message -> failure = message;
		try
		{
			http.customRequest(body != null || method == 'POST' || method == 'PUT', output, null, method);
		}
		catch (e:Dynamic)
		{
			failure = Std.string(e);
		}
		callback({status: status, bytes: output.getBytes(), error: failure});
		#else
		callback({status: 0, bytes: null, error: 'unsupported target'});
		#end
	}
}
