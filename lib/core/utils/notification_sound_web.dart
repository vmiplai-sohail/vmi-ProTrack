import 'dart:js_interop';

@JS('eval')
external JSAny? _jsEval(String code);

void unlockWebAudio() {
  try {
    _jsEval('''
      (function() {
        var AC = window.AudioContext || window.webkitAudioContext;
        if (!AC) return;
        if (!window.__vmiAudioCtx) window.__vmiAudioCtx = new AC();
        if (window.__vmiAudioCtx.state === 'suspended') {
          window.__vmiAudioCtx.resume().catch(function(){});
        }
      })();
    ''');
  } catch (_) {}
}

void playWebChime({bool critical = false}) {
  try {
    final freq1 = critical ? 880 : 660;
    final freq2 = critical ? 660 : 880;
    _jsEval('''
      (function() {
        try {
          var AC = window.AudioContext || window.webkitAudioContext;
          if (!AC) return;
          var ctx = window.__vmiAudioCtx || (window.__vmiAudioCtx = new AC());
          if (ctx.state === 'suspended') ctx.resume().catch(function(){});
          var now = ctx.currentTime;
          var osc = ctx.createOscillator();
          var gain = ctx.createGain();
          osc.type = 'sine';
          osc.frequency.setValueAtTime($freq1, now);
          osc.frequency.setValueAtTime($freq2, now + 0.14);
          gain.gain.setValueAtTime(0.001, now);
          gain.gain.exponentialRampToValueAtTime(0.18, now + 0.03);
          gain.gain.exponentialRampToValueAtTime(0.001, now + 0.38);
          osc.connect(gain);
          gain.connect(ctx.destination);
          osc.start(now);
          osc.stop(now + 0.40);
        } catch (e) {}
      })();
    ''');
  } catch (_) {}
}
