package spotify;

import haxe.Json;
import haxe.io.Bytes;
import spotify.SpotifyHttp.SpotifyResponse;
import spotify.SpotifyTypes;

typedef SpotifyPlayOptions =
{
	@:optional var contextUri:String;
	@:optional var uris:Array<String>;
	@:optional var offsetIndex:Int;
	@:optional var offsetUri:String;
	@:optional var positionMs:Int;
	@:optional var deviceId:String;
}

class Spotify
{
	public static inline final VERSION:String = '1.0.0';
	public static final AUTHORIZE_URL:String = 'https://accounts.spotify.com/authorize';
	public static final TOKEN_URL:String = 'https://accounts.spotify.com/api/token';
	public static final API_URL:String = 'https://api.spotify.com/v1';
	public static final DEFAULT_SCOPES:Array<String> = [
		'user-read-private',
		'user-read-playback-state',
		'user-modify-playback-state',
		'user-read-currently-playing',
		'playlist-read-private',
		'playlist-read-collaborative',
		'user-library-read'
	];

	public var clientId(default, null):String;
	public var redirectPort:Int;
	public var redirectPath:String;
	public var scopes:Array<String>;
	public var loginTimeout:Float = 300;
	public var successPage:String = '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Spotify</title></head><body style="background:#121212;color:#fff;font-family:sans-serif;text-align:center;padding-top:20vh"><h2 style="color:#1DB954">Logged in</h2><p>You can go back to the game.</p></body></html>';
	public var failurePage:String = '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Spotify</title></head><body style="background:#121212;color:#fff;font-family:sans-serif;text-align:center;padding-top:20vh"><h2 style="color:#e22134">Login failed</h2><p>You can go back to the game and try again.</p></body></html>';

	public var tokens(default, null):Null<SpotifyTokens> = null;
	public var user(default, null):Null<SpotifyUser> = null;
	public var loggingIn(default, null):Bool = false;
	public var loggedIn(get, never):Bool;
	public var redirectUri(get, never):String;

	public var openUrl:Null<String->Void> = null;
	public var onLogin:Null<SpotifyUser->Void> = null;
	public var onLoginFailed:Null<String->Void> = null;
	public var onLogout:Null<Void->Void> = null;
	public var onTokensChanged:Null<Null<SpotifyTokens>->Void> = null;
	public var onError:Null<SpotifyError->Void> = null;

	var verifier:String = '';
	var state:String = '';
	var loginStarted:Float = 0;
	var refreshing:Bool = false;
	var waiting:Array<Bool->Void> = [];

	public function new(clientId:String, redirectPort:Int = 8898, redirectPath:String = '/callback', ?scopes:Array<String>)
	{
		this.clientId = clientId;
		this.redirectPort = redirectPort;
		this.redirectPath = redirectPath;
		this.scopes = scopes ?? DEFAULT_SCOPES.copy();
		#if lime
		openUrl = url -> lime.system.System.openURL(url);
		#end
	}

	function get_loggedIn():Bool
	{
		return tokens != null && tokens.refreshToken.length > 0;
	}

	function get_redirectUri():String
	{
		return 'http://127.0.0.1:$redirectPort$redirectPath';
	}

	public function authorizeUrl():String
	{
		return AUTHORIZE_URL + '?' + SpotifyCrypto.form([
			{name: 'client_id', value: clientId},
			{name: 'response_type', value: 'code'},
			{name: 'redirect_uri', value: redirectUri},
			{name: 'code_challenge_method', value: 'S256'},
			{name: 'code_challenge', value: SpotifyCrypto.codeChallenge(verifier)},
			{name: 'state', value: state},
			{name: 'scope', value: scopes.join(' ')}
		]);
	}

	public function login():Bool
	{
		#if cpp
		cancelLogin();
		verifier = SpotifyCrypto.randomString(96);
		state = SpotifyCrypto.randomString(24);
		if (verifier.length == 0 || state.length == 0)
		{
			failLogin('Could not create a secure login code');
			return false;
		}
		if (!SpotifyNative.serverStart(redirectPort))
		{
			failLogin('Could not listen on port $redirectPort');
			return false;
		}
		loggingIn = true;
		loginStarted = haxe.Timer.stamp();
		final url:String = authorizeUrl();
		if (openUrl != null)
			openUrl(url);
		return true;
		#else
		failLogin('Login is only available on native targets');
		return false;
		#end
	}

	public function cancelLogin():Void
	{
		#if cpp
		SpotifyNative.serverStop();
		#end
		loggingIn = false;
	}

	public function update():Void
	{
		#if cpp
		if (!loggingIn)
			return;
		if (loginTimeout > 0 && haxe.Timer.stamp() - loginStarted > loginTimeout)
		{
			cancelLogin();
			failLogin('Login timed out');
			return;
		}
		if (SpotifyNative.serverPoll() != 1)
			return;
		final path:String = SpotifyNative.serverRequestPath().toString();
		if (!StringTools.startsWith(path, redirectPath))
		{
			SpotifyNative.serverRespond('');
			return;
		}
		final query:Map<String, String> = SpotifyCrypto.query(path);
		if (query.get('state') != state)
		{
			SpotifyNative.serverRespond(failurePage);
			cancelLogin();
			failLogin('Login state did not match');
			return;
		}
		if (query.exists('error') || !query.exists('code'))
		{
			SpotifyNative.serverRespond(failurePage);
			cancelLogin();
			failLogin(query.get('error') ?? 'No authorization code');
			return;
		}
		SpotifyNative.serverRespond(successPage);
		cancelLogin();
		exchangeCode(query.get('code'));
		#end
	}

	function exchangeCode(code:String):Void
	{
		final body:String = SpotifyCrypto.form([
			{name: 'grant_type', value: 'authorization_code'},
			{name: 'code', value: code},
			{name: 'redirect_uri', value: redirectUri},
			{name: 'client_id', value: clientId},
			{name: 'code_verifier', value: verifier}
		]);
		SpotifyHttp.request('POST', TOKEN_URL, [], body, 'application/x-www-form-urlencoded', function(response:SpotifyResponse)
		{
			final data:Dynamic = parseJson(response);
			if (response.status != 200 || data == null || Reflect.field(data, 'access_token') == null)
			{
				failLogin(SpotifyParser.error(response.status, data, response.error ?? 'Token request failed').message);
				return;
			}
			applyTokens(data);
			fetchUser(ok ->
			{
				if (onLogin != null)
					onLogin(user);
			});
		});
	}

	function failLogin(message:String):Void
	{
		loggingIn = false;
		if (onLoginFailed != null)
			onLoginFailed(message);
	}

	function applyTokens(data:Dynamic):Void
	{
		final expires:Int = SpotifyParser.int(data, 'expires_in', 3600);
		tokens = {
			accessToken: SpotifyParser.string(data, 'access_token'),
			refreshToken: SpotifyParser.string(data, 'refresh_token', tokens == null ? '' : tokens.refreshToken),
			expiresAt: Date.now().getTime() / 1000 + expires,
			scope: SpotifyParser.string(data, 'scope', tokens == null ? scopes.join(' ') : tokens.scope)
		};
		if (onTokensChanged != null)
			onTokensChanged(tokens);
	}

	public function restore(saved:Null<String>):Bool
	{
		if (saved == null || saved.length == 0)
			return false;
		try
		{
			final data:Dynamic = Json.parse(saved);
			final refresh:String = SpotifyParser.string(data, 'refreshToken');
			if (refresh.length == 0)
				return false;
			tokens = {
				accessToken: SpotifyParser.string(data, 'accessToken'),
				refreshToken: refresh,
				expiresAt: Std.parseFloat(SpotifyParser.string(data, 'expiresAt', '0')),
				scope: SpotifyParser.string(data, 'scope')
			};
			return true;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	public function serialize():Null<String>
	{
		return tokens == null ? null : Json.stringify(tokens);
	}

	public function logout():Void
	{
		cancelLogin();
		tokens = null;
		user = null;
		if (onTokensChanged != null)
			onTokensChanged(null);
		if (onLogout != null)
			onLogout();
	}

	public function refresh(callback:Bool->Void):Void
	{
		if (tokens == null || tokens.refreshToken.length == 0)
		{
			callback(false);
			return;
		}
		waiting.push(callback);
		if (refreshing)
			return;
		refreshing = true;
		final body:String = SpotifyCrypto.form([
			{name: 'grant_type', value: 'refresh_token'},
			{name: 'refresh_token', value: tokens.refreshToken},
			{name: 'client_id', value: clientId}
		]);
		SpotifyHttp.request('POST', TOKEN_URL, [], body, 'application/x-www-form-urlencoded', function(response:SpotifyResponse)
		{
			refreshing = false;
			final data:Dynamic = parseJson(response);
			final ok:Bool = response.status == 200 && data != null && Reflect.field(data, 'access_token') != null;
			if (ok)
				applyTokens(data);
			else if (response.status == 400 || response.status == 401)
				logout();
			final callbacks:Array<Bool->Void> = waiting;
			waiting = [];
			for (entry in callbacks)
				entry(ok);
		});
	}

	function ensureToken(callback:Bool->Void):Void
	{
		if (tokens == null)
		{
			callback(false);
			return;
		}
		if (tokens.accessToken.length > 0 && tokens.expiresAt - Date.now().getTime() / 1000 > 60)
		{
			callback(true);
			return;
		}
		refresh(callback);
	}

	public function api(method:String, path:String, ?query:Array<{name:String, value:String}>, ?body:Dynamic, callback:(Dynamic, Null<SpotifyError>) -> Void,
			retried:Bool = false):Void
	{
		ensureToken(function(ok:Bool)
		{
			if (!ok)
			{
				report(callback, {status: 401, message: 'Not logged in', reason: 'UNAUTHORIZED'});
				return;
			}
			var url:String = API_URL + path;
			if (query != null && query.length > 0)
				url += (url.indexOf('?') < 0 ? '?' : '&') + SpotifyCrypto.form(query);
			final text:Null<String> = body == null ? null : Json.stringify(body);
			SpotifyHttp.request(method, url, ['Authorization' => 'Bearer ' + tokens.accessToken], text, text == null ? null : 'application/json',
				function(response:SpotifyResponse)
				{
					if (response.status == 401 && !retried && tokens != null)
					{
						tokens.expiresAt = 0;
						api(method, path, query, body, callback, true);
						return;
					}
					final data:Dynamic = parseJson(response);
					if (response.status >= 200 && response.status < 300)
					{
						callback(data, null);
						return;
					}
					report(callback, SpotifyParser.error(response.status, data, response.error ?? 'Request failed'));
				});
		});
	}

	function report(callback:(Dynamic, Null<SpotifyError>) -> Void, error:SpotifyError):Void
	{
		if (onError != null)
			onError(error);
		callback(null, error);
	}

	static function parseJson(response:SpotifyResponse):Dynamic
	{
		if (response.bytes == null || response.bytes.length == 0)
			return null;
		try
		{
			return Json.parse(response.bytes.toString());
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	static function deviceQuery(deviceId:Null<String>):Array<{name:String, value:String}>
	{
		return deviceId == null || deviceId.length == 0 ? [] : [{name: 'device_id', value: deviceId}];
	}

	public function fetchUser(callback:Bool->Void):Void
	{
		api('GET', '/me', null, null, (data, error) ->
		{
			if (error == null && data != null)
				user = SpotifyParser.user(data);
			callback(error == null);
		});
	}

	public function getPlaylists(offset:Int, limit:Int, callback:(Null<SpotifyPage<SpotifyPlaylist>>, Null<SpotifyError>) -> Void):Void
	{
		api('GET', '/me/playlists', [{name: 'offset', value: Std.string(offset)}, {name: 'limit', value: Std.string(limit)}], null,
			(data, error) -> callback(error == null ? SpotifyParser.page(data, SpotifyParser.playlist) : null, error));
	}

	public function getPlaylistTracks(playlistId:String, offset:Int, limit:Int, callback:(Null<SpotifyPage<SpotifyTrack>>, Null<SpotifyError>) -> Void):Void
	{
		api('GET', '/playlists/${SpotifyCrypto.urlEncode(playlistId)}/tracks', [{name: 'offset', value: Std.string(offset)}, {name: 'limit', value: Std.string(limit)}],
			null, (data, error) -> callback(error == null ? SpotifyParser.page(data, wrappedTrack) : null, error));
	}

	public function getSavedTracks(offset:Int, limit:Int, callback:(Null<SpotifyPage<SpotifyTrack>>, Null<SpotifyError>) -> Void):Void
	{
		api('GET', '/me/tracks', [{name: 'offset', value: Std.string(offset)}, {name: 'limit', value: Std.string(limit)}], null,
			(data, error) -> callback(error == null ? SpotifyParser.page(data, wrappedTrack) : null, error));
	}

	public function search(text:String, limit:Int, callback:(Null<SpotifyPage<SpotifyTrack>>, Null<SpotifyError>) -> Void):Void
	{
		api('GET', '/search', [{name: 'q', value: text}, {name: 'type', value: 'track'}, {name: 'limit', value: Std.string(limit)}], null,
			(data, error) -> callback(error == null ? SpotifyParser.page(data == null ? null : Reflect.field(data, 'tracks'), SpotifyParser.track) : null, error));
	}

	static function wrappedTrack(entry:Dynamic):Null<SpotifyTrack>
	{
		if (entry == null)
			return null;
		return SpotifyParser.track(Reflect.field(entry, 'track') ?? Reflect.field(entry, 'item'));
	}

	public function getPlayback(callback:(Null<SpotifyPlayback>, Null<SpotifyError>) -> Void):Void
	{
		api('GET', '/me/player', null, null, (data, error) -> callback(error == null ? SpotifyParser.playback(data) : null, error));
	}

	public function getDevices(callback:(Null<Array<SpotifyDevice>>, Null<SpotifyError>) -> Void):Void
	{
		api('GET', '/me/player/devices', null, null, (data, error) ->
		{
			if (error != null)
			{
				callback(null, error);
				return;
			}
			callback([for (entry in SpotifyParser.array(data, 'devices')) SpotifyParser.device(entry)], null);
		});
	}

	public function play(?options:SpotifyPlayOptions, ?callback:Null<SpotifyError>->Void):Void
	{
		final body:Dynamic = {};
		var hasBody:Bool = false;
		if (options != null)
		{
			if (options.contextUri != null)
			{
				Reflect.setField(body, 'context_uri', options.contextUri);
				hasBody = true;
			}
			if (options.uris != null)
			{
				Reflect.setField(body, 'uris', options.uris);
				hasBody = true;
			}
			if (options.offsetUri != null)
			{
				Reflect.setField(body, 'offset', {uri: options.offsetUri});
				hasBody = true;
			}
			else if (options.offsetIndex != null)
			{
				Reflect.setField(body, 'offset', {position: options.offsetIndex});
				hasBody = true;
			}
			if (options.positionMs != null)
			{
				Reflect.setField(body, 'position_ms', options.positionMs);
				hasBody = true;
			}
		}
		api('PUT', '/me/player/play', deviceQuery(options?.deviceId), hasBody ? body : null, (_, error) -> done(callback, error));
	}

	public function pause(?deviceId:String, ?callback:Null<SpotifyError>->Void):Void
	{
		api('PUT', '/me/player/pause', deviceQuery(deviceId), null, (_, error) -> done(callback, error));
	}

	public function next(?deviceId:String, ?callback:Null<SpotifyError>->Void):Void
	{
		api('POST', '/me/player/next', deviceQuery(deviceId), null, (_, error) -> done(callback, error));
	}

	public function previous(?deviceId:String, ?callback:Null<SpotifyError>->Void):Void
	{
		api('POST', '/me/player/previous', deviceQuery(deviceId), null, (_, error) -> done(callback, error));
	}

	public function seek(positionMs:Int, ?deviceId:String, ?callback:Null<SpotifyError>->Void):Void
	{
		final query:Array<{name:String, value:String}> = [{name: 'position_ms', value: Std.string(Std.int(Math.max(0, positionMs)))}];
		api('PUT', '/me/player/seek', query.concat(deviceQuery(deviceId)), null, (_, error) -> done(callback, error));
	}

	public function setVolume(percent:Int, ?deviceId:String, ?callback:Null<SpotifyError>->Void):Void
	{
		final value:Int = Std.int(Math.max(0, Math.min(100, percent)));
		api('PUT', '/me/player/volume', [{name: 'volume_percent', value: Std.string(value)}].concat(deviceQuery(deviceId)), null,
			(_, error) -> done(callback, error));
	}

	public function setShuffle(enabled:Bool, ?deviceId:String, ?callback:Null<SpotifyError>->Void):Void
	{
		api('PUT', '/me/player/shuffle', [{name: 'state', value: enabled ? 'true' : 'false'}].concat(deviceQuery(deviceId)), null,
			(_, error) -> done(callback, error));
	}

	public function setRepeat(mode:String, ?deviceId:String, ?callback:Null<SpotifyError>->Void):Void
	{
		api('PUT', '/me/player/repeat', [{name: 'state', value: mode}].concat(deviceQuery(deviceId)), null, (_, error) -> done(callback, error));
	}

	public function transfer(deviceId:String, playNow:Bool, ?callback:Null<SpotifyError>->Void):Void
	{
		api('PUT', '/me/player', null, {device_ids: [deviceId], play: playNow}, (_, error) -> done(callback, error));
	}

	public function addToQueue(uri:String, ?deviceId:String, ?callback:Null<SpotifyError>->Void):Void
	{
		api('POST', '/me/player/queue', [{name: 'uri', value: uri}].concat(deviceQuery(deviceId)), null, (_, error) -> done(callback, error));
	}

	public function loadImage(url:String, callback:Null<Bytes>->Void):Void
	{
		SpotifyHttp.request('GET', url, [], null, null, response -> callback(response.status == 200 ? response.bytes : null));
	}

	static function done(callback:Null<Null<SpotifyError>->Void>, error:Null<SpotifyError>):Void
	{
		if (callback != null)
			callback(error);
	}

	public static function progressOf(playback:Null<SpotifyPlayback>):Int
	{
		if (playback == null)
			return 0;
		var progress:Float = playback.progressMs;
		if (playback.playing)
			progress += (haxe.Timer.stamp() - playback.receivedAt) * 1000;
		if (playback.track != null)
			progress = Math.min(progress, playback.track.durationMs);
		return Std.int(progress);
	}

	public static function formatTime(ms:Int):String
	{
		final seconds:Int = Std.int(Math.max(0, ms) / 1000);
		return Std.int(seconds / 60) + ':' + StringTools.lpad(Std.string(seconds % 60), '0', 2);
	}
}
