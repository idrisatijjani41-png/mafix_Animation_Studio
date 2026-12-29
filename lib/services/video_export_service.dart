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
    String? audioPath,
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
    final hasAudio = audioPath != null && await File(audioPath).exists();

    final args = <String>[
      '-y',
      '-hide_banner',
      '-loglevel', 'error',
      '-framerate', '$fps',
      '-i', '${framesDirectory.path}/frame_%06d.png',
    ];
    if (hasAudio) {
      args.addAll(['-i', audioPath!]);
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
    if (hasAudio) {
      args.addAll(['-c:a', 'aac', '-b:a', '128k']);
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
