import 'package:firefly/Model/models.dart';
import 'package:material_ui/material_ui.dart';

const _images = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'bmp'};
const _videos = {'mp4', 'mkv', 'mov', '3gp', 'webm', 'avi', 'm4v'};

String extOf(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

MsgKind kindForName(String name) {
  final e = extOf(name);
  if (_images.contains(e)) return MsgKind.image;
  if (_videos.contains(e)) return MsgKind.video;
  return MsgKind.file;
}

String mimeForName(String name) {
  switch (extOf(name)) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'png':
      return 'image/png';
    case 'webp':
      return 'image/webp';
    case 'gif':
      return 'image/gif';
    case 'heic':
    case 'heif':
      return 'image/heic';
    case 'mp4':
    case 'm4v':
      return 'video/mp4';
    case 'mkv':
      return 'video/x-matroska';
    case 'mov':
      return 'video/quicktime';
    case 'webm':
      return 'video/webm';
    case '3gp':
      return 'video/3gpp';
    case 'pdf':
      return 'application/pdf';
    case 'txt':
      return 'text/plain';
    case 'zip':
      return 'application/zip';
    case 'mp3':
      return 'audio/mpeg';
    case 'apk':
      return 'application/vnd.android.package-archive';
    default:
      return 'application/octet-stream';
  }
}

IconData iconForName(String name) {
  switch (extOf(name)) {
    case 'pdf':
      return Icons.picture_as_pdf_rounded;
    case 'zip':
    case 'rar':
    case '7z':
    case 'tar':
    case 'gz':
      return Icons.folder_zip_rounded;
    case 'mp3':
    case 'wav':
    case 'flac':
    case 'ogg':
    case 'm4a':
      return Icons.audiotrack_rounded;
    case 'doc':
    case 'docx':
    case 'txt':
    case 'md':
      return Icons.description_rounded;
    case 'xls':
    case 'xlsx':
    case 'csv':
      return Icons.table_chart_rounded;
    case 'apk':
      return Icons.android_rounded;
    default:
      return kindForName(name) == MsgKind.video
          ? Icons.movie_rounded
          : Icons.insert_drive_file_rounded;
  }
}

Color colorForName(String name) {
  switch (extOf(name)) {
    case 'pdf':
      return const Color(0xFFE5484D);
    case 'zip':
    case 'rar':
    case '7z':
      return const Color(0xFFF5A524);
    case 'mp3':
    case 'wav':
    case 'flac':
      return const Color(0xFF9B6BFF);
    case 'doc':
    case 'docx':
    case 'txt':
      return const Color(0xFF3E9BFF);
    case 'xls':
    case 'xlsx':
    case 'csv':
      return const Color(0xFF2FBF71);
    case 'apk':
      return const Color(0xFF3DDC84);
    default:
      return const Color(0xFF8A8F98);
  }
}
