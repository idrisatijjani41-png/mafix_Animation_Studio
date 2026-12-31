import 'dart:io';
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:path_provider/path_provider.dart';

/// Encodes raw frames to MP4 in short segments, then joins them and adds audio.
/// This avoids PNG compression and keeps temporary storage small on 4 GB phones.
class VideoExportService {
  Future<Directory> createFrameDirectory() async {
    final root = await getTemporaryDirectory();
    final directory = Directory(
      '${root.path}/mafix_export_${DateTime.now().millisecondsSinceEpoch}',
    );
    await directory.create(recursive: true);
    return directory;
  }

  /// Frames per segment. Raw frames of only one segment are on disk at a time.
  static const int segmentFrames = 48;

  final List<String> _segments = [];
  RandomAccessFile? _raw;
  int _rawFrames = 0;
  int _rawWidth = 0;
  int _rawHeight = 0;
  String? _codec;

  /// Call once before the first frame of every export.
  Future<void> begin() async {
    await _raw?.close();
    _raw = null;
    _rawFrames = 0;
    _codec = null;
    _segments.clear();
  }

  /// Adds one raw RGBA frame. Encodes a segment when enough frames are ready.
  Future<void> addFrame({
    required Directory directory,
    required Uint8List rgba,
    required int sourceWidth,
    required int sourceHeight,
    required int width,
    required int height,
    required int fps,
  }) async {
    if (_raw != null &&
        (sourceWidth != _rawWidth || sourceHeight != _rawHeight)) {
      await _flush(directory, width, height, fps);
    }
    _raw ??= await File('${directory.path}/segment.rgba')
        .open(mode: FileMode.write);
    _rawWidth = sourceWidth;
    _rawHeight = sourceHeight;
    await _raw!.writeFrom(rgba);
    _rawFrames++;
    if (_rawFrames >= segmentFrames) {
      await _flush(directory, width, height, fps);
    }
  }

  Future<void> _flush(Directory directory, int width, int height, int fps) async {
    if (_raw == null) return;
    await _raw!.close();
    _raw = null;
    final input = File('${directory.path}/segment.rgba');
    final name = 'segment_${_segments.length.toString().padLeft(6, '0')}.mp4';
    final output = '${directory.path}/$name';
    var logs = '';
    // The first segment picks the encoder; all later segments must match it.
    final codecs =
        _codec == null ? const ['h264_mediacodec', 'mpeg4'] : [_codec!];
    for (final codec in codecs) {
      final session = await FFmpegKit.executeWithArguments([
        '-y', '-hide_banner', '-loglevel', 'error',
        '-f', 'rawvideo', '-pix_fmt', 'rgba',
        '-s', '${_rawWidth}x$_rawHeight',
        '-framerate', '$fps',
        '-i', input.path,
        '-vf', 'scale=$width:$height:flags=bilinear,setsar=1',
        '-pix_fmt', 'yuv420p',
        '-c:v', codec,
        '-b:v', width >= 1080 && height >= 1080 ? '6M' : '3M',
        '-an', output,
      ]);
      if (ReturnCode.isSuccess(await session.getReturnCode())) {
        _codec = codec;
        _segments.add(name);
        _rawFrames = 0;
        await input.delete();
        return;
      }
      logs = '$logs\n$codec: ${await session.getAllLogsAsString()}';
    }
    throw StateError('Video segment encoding failed. $logs');
  }

  Future<File> encodeMp4({
    required Directory framesDirectory,
    required int frameCount,
    required int width,
    required int height,
    required int fps,
    List<String> audioPaths = const [],
    List<int> audioStartOffsetsMs = const [],
    List<double> audioVolumes = const [],
    List<int> audioSourceOffsetsMs = const [],
    List<int> audioDurationsMs = const [],
    List<double> audioSpeeds = const [],
  }) async {
    await _flush(framesDirectory, width, height, fps);
    if (_segments.isEmpty) throw StateError('No video frames were captured.');
    if (frameCount < 1) throw ArgumentError.value(frameCount, 'frameCount');
    if (width < 2 || height < 2 || fps < 1) {
      throw ArgumentError('Invalid export dimensions or frame rate.');
    }

    final documents = await getApplicationDocumentsDirectory();
    final outputDirectory = Directory('${documents.path}/MAFIX_Exports');
    await outputDirectory.create(recursive: true);
    final output = File(
      '${outputDirectory.path}/MAFIX_${DateTime.now().millisecondsSinceEpoch}.mp4',
    );
    final duration = frameCount / fps;
    final validAudioPaths = <String>[];
    final validOffsets = <int>[];
    final validVolumes = <double>[];
    final validSourceOffsets = <int>[];
    final validDurations = <int>[];
    final validSpeeds = <double>[];
    for (var i = 0; i < audioPaths.length; i++) {
      if (!await File(audioPaths[i]).exists()) continue;
      validAudioPaths.add(audioPaths[i]);
      validOffsets.add(i < audioStartOffsetsMs.length
          ? audioStartOffsetsMs[i].clamp(0, 86400000).toInt()
          : 0);
      validVolumes.add(i < audioVolumes.length
          ? audioVolumes[i].clamp(0.0, 1.0).toDouble()
          : 1.0);
      validSourceOffsets.add(i < audioSourceOffsetsMs.length
          ? audioSourceOffsetsMs[i].clamp(0, 86400000).toInt()
          : 0);
      final requestedDuration = i < audioDurationsMs.length ? audioDurationsMs[i] : 0;
      validDurations.add(requestedDuration > 0 ? requestedDuration : (duration * 1000).round());
      validSpeeds.add(i < audioSpeeds.length ? audioSpeeds[i].clamp(.5, 2).toDouble() : 1.0);
    }
    final list = File('${framesDirectory.path}/segments.txt');
    await list.writeAsString(
      _segments.map((name) => "file '$name'").join('\n'),
    );
    final args = <String>[
      '-y',
      '-hide_banner',
      '-loglevel', 'error',
      '-f', 'concat',
      '-safe', '0',
      '-i', list.path,
    ];
    for (var i = 0; i < validAudioPaths.length; i++) {
      args.addAll(['-i', validAudioPaths[i]]);
    }
    // Segments are already encoded, so the video is copied, not re-encoded.
    args.addAll(['-t', duration.toStringAsFixed(3), '-c:v', 'copy']);
    if (validAudioPaths.isNotEmpty) {
      final filters = <String>[];
      final mixInputs = <String>[];
      for (var i = 0; i < validAudioPaths.length; i++) {
        final label = 'audio$i';
        final sourceStart = (validSourceOffsets[i] / 1000).toStringAsFixed(3);
        final speed = validSpeeds[i];
        final sourceDuration = (validDurations[i] / 1000 * speed).toStringAsFixed(3);
        final delay = validOffsets[i].clamp(0, (duration * 1000).round());
        filters.add(
          '[${i + 1}:a]atrim=start=$sourceStart:duration=$sourceDuration,'
          'asetpts=PTS-STARTPTS,atempo=${speed.toStringAsFixed(3)},adelay=$delay|$delay,'
          'volume=${validVolumes[i].toStringAsFixed(3)}[$label]',
        );
        mixInputs.add('[$label]');
      }
      if (validAudioPaths.length == 1) {
        filters.add('${mixInputs.single}atrim=duration=${duration.toStringAsFixed(3)}[aout]');
      } else {
        filters.add(
          '${mixInputs.join()}amix=inputs=${validAudioPaths.length}:'
          'duration=longest:dropout_transition=0,'
          'atrim=duration=${duration.toStringAsFixed(3)}[aout]',
        );
      }
      args.addAll([
        '-filter_complex', filters.join(';'),
        '-map', '0:v:0',
        '-map', '[aout]',
        '-c:a', 'aac',
        '-b:a', validAudioPaths.length == 1 ? '128k' : '192k',
      ]);
    } else {
      args.add('-an');
    }
    args.addAll(['-movflags', '+faststart', output.path]);

    final session = await FFmpegKit.executeWithArguments(args);
    if (!ReturnCode.isSuccess(await session.getReturnCode())) {
      final logs = await session.getAllLogsAsString();
      if (await output.exists()) await output.delete();
      throw StateError('MP4 joining or audio mixing failed. $logs');
    }
    if (!await output.exists() || await output.length() == 0) {
      throw StateError('MP4 encoder completed without creating a valid file.');
    }
    return output;
  }

  Future<void> deleteFrames(Directory directory) async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}
