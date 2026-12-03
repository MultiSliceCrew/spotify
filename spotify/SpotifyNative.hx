package spotify;

#if cpp
@:buildXml('<include name="${haxelib:spotify}/project/Build.xml"/>')
@:include('hxspotify.h')
extern class SpotifyNative
{
	@:native('::hxspotify::randomString') static function randomString(length:Int):cpp.ConstCharStar;
	@:native('::hxspotify::sha256Base64Url') static function sha256Base64Url(input:cpp.ConstCharStar):cpp.ConstCharStar;
	@:native('::hxspotify::urlEncode') static function urlEncode(input:cpp.ConstCharStar):cpp.ConstCharStar;
	@:native('::hxspotify::serverStart') static function serverStart(port:Int):Bool;
	@:native('::hxspotify::serverPoll') static function serverPoll():Int;
	@:native('::hxspotify::serverRequestPath') static function serverRequestPath():cpp.ConstCharStar;
	@:native('::hxspotify::serverRespond') static function serverRespond(html:cpp.ConstCharStar):Void;
	@:native('::hxspotify::serverStop') static function serverStop():Void;
	@:native('::hxspotify::serverRunning') static function serverRunning():Bool;
	@:native('::hxspotify::serverPort') static function serverPort():Int;
}
#end
