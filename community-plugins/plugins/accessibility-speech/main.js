function escapeHtml(str) {
  return String(str || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function onload() {
  imladris.ui.addRibbonButton({
    id: "speech-read-selection",
    label: "Read Selection",
    icon: "media-playback-start-symbolic",
    onClick: function () {
      var sel = imladris.editor.getSelectedText();
      if (!sel || !sel.trim()) {
        imladris.ui.showToast("Select text in the editor first to read it aloud.");
        return;
      }
      imladris.speech.speak(sel, 0);
    },
  });

  imladris.ui.addRibbonButton({
    id: "speech-read-doc",
    label: "Read Document",
    icon: "audio-speakers-symbolic",
    onClick: function () {
      var text = imladris.editor.getText();
      if (!text || !text.trim()) {
        imladris.ui.showToast("Active document is empty.");
        return;
      }
      imladris.speech.speak(text, 0);
    },
  });

  imladris.ui.addRibbonButton({
    id: "speech-dictate",
    label: "Dictate (STT)",
    icon: "audio-input-microphone-symbolic",
    onClick: function () {
      var st = imladris.speech.getStatus();
      if (st && st.isListening) {
        imladris.speech.stopDictation();
      } else {
        imladris.speech.startDictation("en");
      }
    },
  });

  imladris.ui.addRibbonButton({
    id: "speech-stop",
    label: "Stop Speech",
    icon: "media-playback-stop-symbolic",
    onClick: function () {
      imladris.speech.stopSpeaking();
      imladris.ui.showToast("Speech stopped.");
    },
  });

  imladris.ui.addRibbonButton({
    id: "speech-studio",
    label: "Speech Studio",
    icon: "preferences-desktop-accessibility-symbolic",
    onClick: function () {
      var st = imladris.speech.getStatus();
      var tts = escapeHtml(st.ttsEngine || "Not found (install speech-dispatcher or espeak-ng)");
      var rec = escapeHtml(st.sttRecorder || "Not found (install pipewire-utils or alsa-utils)");
      var stt = escapeHtml(st.sttEngine || "Not found (install whisper-cli or whisper)");
      var html =
        "<!DOCTYPE html><html lang='en'><head><meta charset='utf-8'>" +
        "<title>Accessibility Speech Studio</title>" +
        "<style>" +
        "body{font-family:system-ui,-apple-system,sans-serif;margin:24px;background:#111827;color:#f9fafb;line-height:1.5;}" +
        "h1{font-size:22px;margin-bottom:8px;}" +
        ".card{background:#1f2937;border:1px solid #374151;border-radius:12px;padding:16px;margin:14px 0;}" +
        ".row{display:flex;justify-content:space-between;padding:6px 0;border-bottom:1px solid #374151;}" +
        ".row:last-child{border-bottom:none;}" +
        ".badge{background:#2563eb;color:#fff;padding:2px 10px;border-radius:999px;font-size:13px;}" +
        "p{color:#d1d5db;}" +
        "</style></head><body>" +
        "<h1>Accessibility Speech Studio (TTS &amp; STT)</h1>" +
        "<p>Use the Extensions ribbon buttons for one-click <strong>Read Selection</strong>, <strong>Read Document</strong>, <strong>Dictate (STT)</strong>, and <strong>Stop Speech</strong>.</p>" +
        "<div class='card' role='region' aria-label='Detected Speech Engines'>" +
        "<div class='row'><span>Text-to-Speech (TTS)</span><span class='badge'>" + tts + "</span></div>" +
        "<div class='row'><span>Audio Capture</span><span class='badge'>" + rec + "</span></div>" +
        "<div class='row'><span>Offline Dictation (STT)</span><span class='badge'>" + stt + "</span></div>" +
        "</div>" +
        "<div class='card'><strong>How Dictation Works:</strong><p>Click <em>Dictate (STT)</em> in the ribbon to start capturing 16 kHz mono audio, then click <em>Dictate (STT)</em> or <em>Stop Speech</em> again to transcribe offline and insert text at the editor cursor.</p></div>" +
        "</body></html>";

      imladris.ui.openWebDialog({
        title: "Accessibility Speech Studio",
        html: html,
        width: 680,
        height: 460,
      });
    },
  });
}
