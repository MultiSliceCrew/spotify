package spotify;

import spotify.SpotifyTypes;

class SpotifyParser
{
	public static function string(value:Dynamic, field:String, fallback:String = ''):String
	{
		if (value == null)
			return fallback;
		final result:Dynamic = Reflect.field(value, field);
		return result == null ? fallback : Std.string(result);
	}

	public static function int(value:Dynamic, field:String, fallback:Int = 0):Int
	{
		if (value == null)
			return fallback;
		final result:Dynamic = Reflect.field(value, field);
		if (result == null)
			return fallback;
		final parsed:Float = Std.isOfType(result, Float) || Std.isOfType(result, Int) ? result : Std.parseFloat(Std.string(result));
		return Math.isNaN(parsed) ? fallback : Std.int(parsed);
	}

	public static function bool(value:Dynamic, field:String, fallback:Bool = false):Bool
	{
		if (value == null)
			return fallback;
		final result:Dynamic = Reflect.field(value, field);
		return result == null ? fallback : result == true;
	}

	public static function array(value:Dynamic, field:String):Array<Dynamic>
	{
		if (value == null)
			return [];
		final result:Dynamic = Reflect.field(value, field);
		return Std.isOfType(result, Array) ? result : [];
	}

	public static function bestImage(images:Array<Dynamic>, preferred:Int = 300):Null<String>
	{
		var best:Null<Dynamic> = null;
		var bestScore:Float = Math.POSITIVE_INFINITY;
		for (image in images)
		{
			if (image == null || Reflect.field(image, 'url') == null)
				continue;
			final width:Int = int(image, 'width', preferred);
			final score:Float = Math.abs(width - preferred);
			if (score < bestScore)
			{
				best = image;
				bestScore = score;
			}
		}
		return best == null ? null : string(best, 'url');
	}

	public static function user(value:Dynamic):SpotifyUser
	{
		return {
			id: string(value, 'id'),
			name: string(value, 'display_name', string(value, 'id')),
			product: string(value, 'product', 'unknown'),
			country: string(value, 'country'),
			imageUrl: bestImage(array(value, 'images'), 64)
		};
	}

	public static function track(value:Dynamic):Null<SpotifyTrack>
	{
		if (value == null || Reflect.field(value, 'uri') == null)
			return null;
		final album:Dynamic = Reflect.field(value, 'album');
		return {
			id: string(value, 'id'),
			uri: string(value, 'uri'),
			name: string(value, 'name'),
			artists: [for (artist in array(value, 'artists')) string(artist, 'name')],
			album: string(album, 'name'),
			albumUri: string(album, 'uri'),
			imageUrl: bestImage(array(album, 'images')),
			durationMs: int(value, 'duration_ms'),
			explicit: bool(value, 'explicit'),
			playable: bool(value, 'is_playable', true)
		};
	}

	public static function playlist(value:Dynamic):Null<SpotifyPlaylist>
	{
		if (value == null || Reflect.field(value, 'uri') == null)
			return null;
		final tracks:Dynamic = Reflect.field(value, 'tracks') ?? Reflect.field(value, 'items');
		return {
			id: string(value, 'id'),
			uri: string(value, 'uri'),
			name: string(value, 'name'),
			owner: string(Reflect.field(value, 'owner'), 'display_name'),
			trackCount: int(tracks, 'total'),
			imageUrl: bestImage(array(value, 'images'))
		};
	}

	public static function device(value:Dynamic):Null<SpotifyDevice>
	{
		if (value == null)
			return null;
		return {
			id: string(value, 'id'),
			name: string(value, 'name'),
			type: string(value, 'type'),
			active: bool(value, 'is_active'),
			restricted: bool(value, 'is_restricted'),
			volume: int(value, 'volume_percent', -1)
		};
	}

	public static function playback(value:Dynamic):Null<SpotifyPlayback>
	{
		if (value == null)
			return null;
		final context:Dynamic = Reflect.field(value, 'context');
		return {
			playing: bool(value, 'is_playing'),
			progressMs: int(value, 'progress_ms'),
			shuffle: bool(value, 'shuffle_state'),
			repeat: string(value, 'repeat_state', 'off'),
			track: track(Reflect.field(value, 'item')),
			device: device(Reflect.field(value, 'device')),
			contextUri: context == null ? null : string(context, 'uri'),
			receivedAt: haxe.Timer.stamp()
		};
	}

	public static function page<T>(value:Dynamic, parse:Dynamic->Null<T>):SpotifyPage<T>
	{
		final items:Array<T> = [];
		for (entry in array(value, 'items'))
		{
			final parsed:Null<T> = parse(entry);
			if (parsed != null)
				items.push(parsed);
		}
		return {
			items: items,
			total: int(value, 'total', items.length),
			offset: int(value, 'offset'),
			next: value != null && Reflect.field(value, 'next') != null
		};
	}

	public static function error(status:Int, value:Dynamic, fallback:String):SpotifyError
	{
		final inner:Dynamic = value == null ? null : Reflect.field(value, 'error');
		if (inner != null && !Reflect.isObject(inner) || Std.isOfType(inner, String))
		{
			return {status: status, message: string(value, 'error_description', Std.string(inner)), reason: Std.string(inner)};
		}
		return {
			status: status,
			message: string(inner, 'message', fallback),
			reason: string(inner, 'reason', status == 401 ? 'UNAUTHORIZED' : (status == 429 ? 'RATE_LIMITED' : ''))
		};
	}
}
