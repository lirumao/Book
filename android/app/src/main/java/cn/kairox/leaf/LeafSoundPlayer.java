package cn.kairox.leaf;

import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.os.Build;
import android.util.Log;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayDeque;
import java.util.ArrayList;

/**
 * Low-latency mixer for Cuelume interaction cues rendered by Dart.
 *
 * One streaming AudioTrack is shared by every voice. Dart sends 48 kHz stereo
 * 16-bit PCM; this player mixes overlapping voices, fades a repeated cue's
 * previous voice out, fades everything on silence, applies the soft-clip output
 * stage and lets the audio device go once a cue has rung out.
 */
final class LeafSoundPlayer {
 private static final int SAMPLE_RATE = 48000;
 private static final int CHUNK_FRAMES = 256;
 private static final int IDLE_RELEASE_MS = 1000;
 /** Mobile speakers need the curated cues a little above Web Audio's home level. */
 private static final float OUTPUT_BOOST = 2.4f;
 private static final int CLIP_POINTS = 1025;
 private static final float CLIP_KNEE = 0.7f;
 private static final float[] CLIP_CURVE = new float[CLIP_POINTS];

 static {
  for (int i = 0; i < CLIP_POINTS; i++) {
   CLIP_CURVE[i] = softClip((2f * i) / (CLIP_POINTS - 1) - 1f);
  }
 }

 private static float softClip(float level) {
  float over = Math.abs(level) - CLIP_KNEE;
  if (over <= 0f) return level;
  float shoulder = 1f - CLIP_KNEE;
  return Math.signum(level) * (CLIP_KNEE + over - (over * over) / (2f * shoulder));
 }

 /** Web Audio's WaveShaper: input is clamped to the curve's [-1, 1] domain. */
 private static float curve(float x) {
  if (x <= -1f) return CLIP_CURVE[0];
  if (x >= 1f) return CLIP_CURVE[CLIP_POINTS - 1];
  float position = (x + 1f) * 0.5f * (CLIP_POINTS - 1);
  int index = (int) position;
  if (index >= CLIP_POINTS - 1) return CLIP_CURVE[CLIP_POINTS - 1];
  float fraction = position - index;
  return CLIP_CURVE[index] + (CLIP_CURVE[index + 1] - CLIP_CURVE[index]) * fraction;
 }

 private static final class Voice {
  final short[] pcm;
  final int frames;
  final float volume;
  final String key;
  int frame;
  int fadeLeft;
  int fadeTotal;

  Voice(short[] pcm, float volume, String key) {
   this.pcm = pcm;
   this.frames = pcm.length / 2;
   this.volume = volume;
   this.key = key;
  }

  void fade(int milliseconds) {
   if (fading()) return;
   fadeTotal = Math.max(1, milliseconds * SAMPLE_RATE / 1000);
   fadeLeft = fadeTotal;
  }

  boolean fading() {
   return fadeLeft > 0;
  }
 }

 private static final class Command {
  final short[] pcm;
  final float volume;
  final String key;
  final int fadeMs;
  final boolean silence;

  private Command(short[] pcm, float volume, String key, int fadeMs, boolean silence) {
   this.pcm = pcm;
   this.volume = volume;
   this.key = key;
   this.fadeMs = fadeMs;
   this.silence = silence;
  }

  static Command play(short[] pcm, float volume, String key, int fadeMs) {
   return new Command(pcm, volume, key, fadeMs, false);
  }

  static Command silence() {
   return new Command(null, 0f, "", 0, true);
  }
 }

 private final Object lock = new Object();
 private final ArrayDeque<Command> commands = new ArrayDeque<>();
 private final ArrayList<Voice> voices = new ArrayList<>();
 private final Thread thread;
 private AudioTrack track;
 private volatile boolean running = true;

 LeafSoundPlayer() {
  thread = new Thread(this::run, "leaf-sound");
  thread.setDaemon(true);
  thread.start();
 }

 void play(byte[] data, float volume, String key, int fadeMs) {
  if (data == null || data.length < 4) return;
  short[] pcm = new short[data.length / 2];
  ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(pcm);
  float gain = Float.isFinite(volume) ? Math.max(0f, Math.min(1f, volume)) : 1f;
  synchronized (lock) {
   if (!running) return;
   commands.add(Command.play(pcm, gain, key == null ? "" : key, Math.max(0, fadeMs)));
   lock.notifyAll();
  }
 }

 void silence() {
  synchronized (lock) {
   if (!running) return;
   commands.add(Command.silence());
   lock.notifyAll();
  }
 }

 void release() {
  synchronized (lock) {
   if (!running) return;
   running = false;
   commands.clear();
   lock.notifyAll();
  }
  try {
   thread.join(400);
  } catch (InterruptedException interrupted) {
   Thread.currentThread().interrupt();
  }
  synchronized (lock) {
   dropTrack();
   voices.clear();
  }
 }

 private void apply(Command command) {
  if (command.silence) {
   for (Voice voice : voices) voice.fade(15);
   return;
  }
  if (!command.key.isEmpty() && command.fadeMs > 0) {
   for (Voice voice : voices) {
    if (command.key.equals(voice.key)) voice.fade(command.fadeMs);
   }
  }
  if (command.pcm.length >= 2) {
   voices.add(new Voice(command.pcm, command.volume, command.key));
  }
 }

 private boolean startTrack() {
  int minimum = AudioTrack.getMinBufferSize(
   SAMPLE_RATE, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT);
  int buffer = Math.max(minimum > 0 ? minimum : 0, CHUNK_FRAMES * 4 * 4);
  // Media volume keeps feedback audible even when the phone silences system
  // sounds or the ringer; no audio focus request is made, so music keeps playing.
  AudioAttributes attributes = new AudioAttributes.Builder()
   .setUsage(AudioAttributes.USAGE_MEDIA)
   .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
   .build();
  AudioFormat format = new AudioFormat.Builder()
   .setSampleRate(SAMPLE_RATE)
   .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
   .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
   .build();
  for (int attempt = 0; attempt < 2; attempt++) {
   AudioTrack.Builder builder = new AudioTrack.Builder()
    .setAudioAttributes(attributes)
    .setAudioFormat(format)
    .setBufferSizeInBytes(buffer)
    .setTransferMode(AudioTrack.MODE_STREAM);
   if (attempt == 0 && Build.VERSION.SDK_INT >= 26) {
    builder.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY);
   }
   AudioTrack created = null;
   try {
    created = builder.build();
    if (created.getState() != AudioTrack.STATE_INITIALIZED) {
     created.release();
     continue;
    }
    created.play();
    if (created.getPlayState() != AudioTrack.PLAYSTATE_PLAYING) {
     created.release();
     continue;
    }
    track = created;
    return true;
   } catch (RuntimeException unavailable) {
    if (created != null) {
     try {
      created.release();
     } catch (RuntimeException ignored) {
      // The failed track owns nothing recoverable.
     }
    }
    Log.w("LeafSound", "startTrack attempt " + attempt + " failed", unavailable);
   }
  }
  return false;
 }

 private void dropTrack() {
  AudioTrack current = track;
  track = null;
  if (current == null) return;
  try {
   current.stop();
  } catch (RuntimeException ignored) {
   // Already stopped or released.
  }
  try {
   current.release();
  } catch (RuntimeException ignored) {
   // Nothing left to let go.
  }
 }

 private void run() {
  final short[] output = new short[CHUNK_FRAMES * 2];
  long idleSince = 0;
  while (true) {
   Command command;
   synchronized (lock) {
    while (running && commands.isEmpty() && voices.isEmpty()) {
     if (track != null) {
      long now = System.currentTimeMillis();
      if (idleSince == 0) {
       idleSince = now;
      } else if (now - idleSince >= IDLE_RELEASE_MS) {
       dropTrack();
       idleSince = 0;
      }
     }
     try {
      lock.wait(track == null ? 0 : 200);
     } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt();
      break;
     }
    }
    if (!running) break;
    command = commands.poll();
   }
   if (command != null) apply(command);
   if (voices.isEmpty()) continue;
   if (track == null) {
    if (!startTrack()) {
     voices.clear();
     continue;
    }
    idleSince = 0;
   }
   for (int frame = 0; frame < CHUNK_FRAMES; frame++) {
    float left = 0f, right = 0f;
    for (int i = voices.size() - 1; i >= 0; i--) {
     Voice voice = voices.get(i);
     if (voice.frame >= voice.frames) {
      voices.remove(i);
      continue;
     }
     float gain = voice.volume * OUTPUT_BOOST;
     if (voice.fading()) {
      gain *= (float) voice.fadeLeft / voice.fadeTotal;
      voice.fadeLeft--;
     }
     int at = voice.frame * 2;
     left += voice.pcm[at] * (gain / 32767f);
     right += voice.pcm[at + 1] * (gain / 32767f);
     voice.frame++;
    }
    output[frame * 2] = quantize(curve(left));
    output[frame * 2 + 1] = quantize(curve(right));
   }
   int written;
   try {
    written = track.write(output, 0, output.length, AudioTrack.WRITE_BLOCKING);
   } catch (RuntimeException failure) {
    written = -1;
   }
   if (written < 0) {
    Log.w("LeafSound", "write failed: " + written);
    dropTrack();
    voices.clear();
   }
  }
  dropTrack();
 }

 private static short quantize(float value) {
  int sample = Math.round(value * 32767f);
  if (sample > 32767) sample = 32767;
  if (sample < -32768) sample = -32768;
  return (short) sample;
 }
}
