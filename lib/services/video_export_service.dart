import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:path_provider/path_provider.dart';

/// Encodes numbered PNG frames to MP4. Only one captured frame is held in
/// memory by the editor at a time, which is important on 4 GB Android phones.
class VideoExportService {
  Future<Directory> createFrameDirectory() async {
    final root = await getTemporaryDirectory();
    final directory = Directory(
      '${root.path}/mafix_export_${DateTime.now().millisecondsSinceEpoch}',
    );
    await directory.create(recursive: true);
    return directory;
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
  }) async {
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
    for (var i = 0; i < audioPaths.length; i++) {
      if (!await File(audioPaths[i]).exists()) continue;
      validAudioPaths.add(audioPaths[i]);
      validOffsets.add(i < audioStartOffsetsMs.length
          ? audioStartOffsetsMs[i].clamp(0, 86400000).toInt()
          : 0);
      validVolumes.add(i < audioVolumes.length
          ? audioVolumes[i].clamp(0.0, 1.0).toDouble()
          : 1.0);
    }
    final args = <String>[
      '-y',
      '-hide_banner',
      '-loglevel', 'error',
      '-framerate', '$fps',
      '-i', '${framesDirectory.path}/frame_%06d.png',
    ];
    for (var i = 0; i < validAudioPaths.length; i++) {
      if (validOffsets[i] > 0) {
        args.addAll([
          '-itsoffset',
          (validOffsets[i] / 1000).toStringAsFixed(3),
        ]);
      }
      args.addAll(['-i', validAudioPaths[i]]);
    }
    args.addAll([
      '-t', duration.toStringAsFixed(3),
      '-vf', 'scale=$width:$height:flags=lanczos,setsar=1',
      '-pix_fmt', 'yuv420p',
      // Android's MediaCodec encoder avoids bundling GPL x264. The Full
      // FFmpegKit package intentionally excludes GPL codecs.
      '-c:v', 'h264_mediacodec',
      '-b:v', width >= 1080 ? '6M' : '3M',
      '-r', '$fps',
    ]);
    if (validAudioPaths.length == 1) {
      args.addAll([
        '-map', '0:v:0',
        '-map', '1:a:0',
        '-af', 'volume=${validVolumes.first.toStringAsFixed(2)}',
        '-c:a', 'aac', '-b:a', '128k',
      ]);
    } else if (validAudioPaths.length > 1) {
      final filters = <String>[];
      final mixInputs = <String>[];
      for (var i = 0; i < validAudioPaths.length; i++) {
        final label = 'audio$i';
        filters.add(
          '[${i + 1}:a]volume=${validVolumes[i].toStringAsFixed(2)}[$label]',
        );
        mixInputs.add('[$label]');
      }
      filters.add(
        '${mixInputs.join()}amix=inputs=${validAudioPaths.length}:'
        'duration=longest:dropout_transition=0[aout]',
      );
      args.addAll([
        '-filter_complex', filters.join(';'),
        '-map', '0:v:0',
        '-map', '[aout]',
        '-c:a', 'aac', '-b:a', '192k',
      ]);
    } else {
      args.add('-an');
    }
    args.addAll(['-movflags', '+faststart', output.path]);

    var session = await FFmpegKit.executeWithArguments(args);
    var code = await session.getReturnCode();
    String? hardwareLogs;
    if (!ReturnCode.isSuccess(code)) {
      hardwareLogs = await session.getAllLogsAsString();
      // Some Android vendors expose no usable H.264 MediaCodec encoder. Retry
      // with FFmpeg's built-in MPEG-4 Part 2 encoder so export can still finish.
      if (await output.exists()) await output.delete();
      final fallbackArgs = [...args];
      final encoderIndex = fallbackArgs.indexOf('h264_mediacodec');
      if (encoderIndex >= 0) fallbackArgs[encoderIndex] = 'mpeg4';
      session = await FFmpegKit.executeWithArguments(fallbackArgs);
      code = await session.getReturnCode();
    }
    if (!ReturnCode.isSuccess(code)) {
      final logs = await session.getAllLogsAsString();
      throw StateError(
        'MP4 encoding failed with both Android H.264 and MPEG-4 fallback. '
        'Hardware log: ${hardwareLogs ?? 'not available'}. '
        'Fallback log: ${logs ?? 'not available'}.',
      );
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
