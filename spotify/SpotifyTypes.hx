package spotify;

typedef SpotifyTokens =
{
	var accessToken:String;
	var refreshToken:String;
	var expiresAt:Float;
	var scope:String;
}

typedef SpotifyError =
{
	var status:Int;
	var message:String;
	var reason:String;
}

typedef SpotifyImage =
{
	var url:String;
	var width:Int;
	var height:Int;
}

typedef SpotifyUser =
{
	var id:String;
	var name:String;
	var product:String;
	var country:String;
	var imageUrl:Null<String>;
}

typedef SpotifyTrack =
{
	var id:String;
	var uri:String;
	var name:String;
	var artists:Array<String>;
	var album:String;
	var albumUri:String;
	var imageUrl:Null<String>;
	var durationMs:Int;
	var explicit:Bool;
	var playable:Bool;
}

typedef SpotifyPlaylist =
{
	var id:String;
	var uri:String;
	var name:String;
	var owner:String;
	var trackCount:Int;
	var imageUrl:Null<String>;
}

typedef SpotifyDevice =
{
	var id:String;
	var name:String;
	var type:String;
	var active:Bool;
	var restricted:Bool;
	var volume:Int;
}

typedef SpotifyPlayback =
{
	var playing:Bool;
	var progressMs:Int;
	var shuffle:Bool;
	var repeat:String;
	var track:Null<SpotifyTrack>;
	var device:Null<SpotifyDevice>;
	var contextUri:Null<String>;
	var receivedAt:Float;
}

typedef SpotifyPage<T> =
{
	var items:Array<T>;
	var total:Int;
	var offset:Int;
	var next:Bool;
}
