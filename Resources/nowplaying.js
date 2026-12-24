// Prints one JSON line whenever the playing track changes, and a heartbeat every few seconds.
// It runs under osascript because macOS 15.4 and later only answer Apple-signed programs here.
ObjC.import('Foundation');
function run() {
  $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
  const R = $.NSClassFromString('MRNowPlayingRequest');
  const out = $.NSFileHandle.fileHandleWithStandardOutput;
  const say = o => out.writeData($(JSON.stringify(o) + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
  const nil = x => !x || (x.isNil && x.isNil());
  const K = 'kMRMediaRemoteNowPlayingInfo';
  let last = '', lastArt = '', quiet = 0;
  // Leaves after about an hour so its memory never builds up; Sill starts a fresh one.
  for (let n = 0; n < 3600; n++) {
    let o = { playing: false };
    try {
      const item = R.localNowPlayingItem, path = R.localNowPlayingPlayerPath;
      const info = nil(item) ? null : item.nowPlayingInfo;
      if (!nil(info)) {
        const text = k => { const v = info.objectForKey(K + k); return nil(v) ? null : String(ObjC.unwrap(v)); };
        const num = k => { const v = info.objectForKey(K + k); return nil(v) ? null : Number(ObjC.unwrap(v)); };
        const stamp = info.objectForKey(K + 'Timestamp');
        o = { playing: !!R.localIsPlaying, title: text('Title'), artist: text('Artist'), album: text('Album'),
              duration: num('Duration'), elapsed: num('ElapsedTime'), rate: num('PlaybackRate'),
              stamp: nil(stamp) ? null : Number(stamp.timeIntervalSince1970) };
        if (!nil(path) && !nil(path.client)) {
          const own = path.client.bundleIdentifier, parent = path.client.parentApplicationBundleIdentifier;
          o.app = nil(parent) ? (nil(own) ? null : ObjC.unwrap(own)) : ObjC.unwrap(parent);
        }
        const art = info.objectForKey(K + 'ArtworkData');
        const artKey = [o.title, o.artist, nil(art) ? 0 : Number(art.length)].join('|');
        if (artKey !== lastArt) {
          lastArt = artKey;
          o.art = nil(art) ? '' : ObjC.unwrap(art.base64EncodedStringWithOptions(0));
        }
      }
    } catch (e) { o = { playing: false }; }
    const key = JSON.stringify(o);
    if (key !== last) { say(o); delete o.art; last = JSON.stringify(o); quiet = 0; }
    else if (++quiet >= 5) { say({ beat: true }); quiet = 0; }
    delay(1);
  }
}
