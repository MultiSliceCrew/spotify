# spotify

Haxe and C++ support for the Spotify Web API.

- PKCE login (no client secret) with a native C++ loopback server for the redirect
- Native SHA-256, secure random and URL encoding
- Playback: play, pause, next, previous, seek, volume, shuffle, repeat, queue and device transfer
- Library: profile, playlists, playlist tracks, liked songs and search
- Token refresh, saving and restoring

Audio is played by a Spotify app (phone, desktop, web player or speaker) that is logged in with the same account. Playback control needs Spotify Premium.

## Setup

1. Create an app on the [Spotify developer dashboard](https://developer.spotify.com/dashboard).
2. Add `http://127.0.0.1:8898/callback` as a redirect URI (or the port and path you pass to `new Spotify`).
3. Enable the Web API for the app.

```xml
<haxelib name="spotify" />
```

## Usage

```haxe
final spotify = new spotify.Spotify('your client id');
spotify.restore(savedTokens);
spotify.onTokensChanged = tokens -> save(spotify.serialize());
spotify.onLogin = user -> showUser(user);
spotify.onLoginFailed = message -> showError(message);

spotify.login();

function update() spotify.update();

spotify.getPlaylists(0, 50, (page, error) -> {
	if (page != null) spotify.play({contextUri: page.items[0].uri});
});

spotify.getPlayback((playback, error) -> {
	if (playback != null && playback.track != null) showTrack(playback.track);
});
```

Call `update()` every frame while logging in. With Lime, requests run on Lime's HTTP thread pool and the browser is opened with `lime.system.System.openURL`. Without Lime, `haxe.Http` is used and you can set `openUrl` yourself.
