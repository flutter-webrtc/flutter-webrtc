# Desktop engine teardown regression check

`example/lib/engine_teardown_smoke.dart` quits the app while the plugin still
holds live objects. It sets up two peer connections in loopback with a video
track and a remote renderer. Then it keeps creating data channels on the
offering side, so `OnDataChannel` keeps firing on the answering side. While that
continues, it quits:

* On Windows it posts `WM_CLOSE` to the runner window, the same path as the
  close button. `exitApplication(AppExitType.required)` cannot be used there:
  the runner template then crashes while it destroys the view, also in an app
  with no WebRTC objects.
* On Linux it calls `ServicesBinding.instance.exitApplication`.

On Windows the engine then destroys the plugin on the platform thread while the
raster thread and the libwebrtc threads still run. On Linux the plugin is never
destroyed: `flutter_web_r_t_c_plugin_register_with_registrar` keeps its
`PluginRegistrar` in a static that is never freed. There the check only covers
quitting with live objects, not the plugin teardown.

The video source is chosen with `--dart-define=TEARDOWN_VIDEO=...`:

* `screen` (default): the first screen, through `getDisplayMedia`.
* `camera`: `getUserMedia`.
* `none`: data channels only.

No account, ICE server or network access is needed.

Dart cannot report anything after the engine is gone, so the result is the
process exit code: `0` passes. A crash in the plugin teardown shows up as
`0xC0000005` or `0xC0000409` on Windows and as a signal (for example `139`) on
Linux. A Dart failure before the quit exits with code `1`.

Build once, then run the binary several times. The crash depends on thread
timing.

Windows (PowerShell, from `example`):

```powershell
flutter build windows --release -t lib/engine_teardown_smoke.dart
1..20 | ForEach-Object {
  $p = Start-Process .\build\windows\x64\runner\Release\flutter_webrtc_example.exe -Wait -PassThru
  '{0}: 0x{1:X}' -f $_, $p.ExitCode
}
```

Linux (from `example`):

```sh
flutter build linux --release -t lib/engine_teardown_smoke.dart
for i in $(seq 20); do
  ./build/linux/x64/release/bundle/flutter_webrtc_example; echo "$i: $?"
done
```

Without a display, run the loop under `xvfb-run -a`. libwebrtc aborts on start
(`Failed to initialize the ADM`) when there is no audio device, so a headless
machine also needs a PulseAudio server, for example with a null sink.

## Failure being exercised

`~FlutterWebRTC` used to be empty, so the plugin teardown was only member
destruction:

* Video renderers were freed while they were still sinks of their tracks and
  their textures were still registered. Capture and decoder threads then called
  `OnFrame` on freed renderers, and the raster thread copied freed pixel
  buffers.
* Peer connection and data channel observers were freed while their
  connections were open and still called them.
* `~FlutterWebRTCBase` called `LibWebRTC::Terminate()` while connections,
  tracks and capturers were still alive.

`~FlutterWebRTC` now disposes the renderers and unregisters their textures.
Under the lock it sets `shutting_down_` and takes the data channel observer
map. `OnDataChannel` checks the flag under the same lock and registers no
observer after that. The destructor unregisters the observers it took, closes
the peer connections and deregisters their observers, and stops the
capturers. It frees the observers only after the connections are closed.
