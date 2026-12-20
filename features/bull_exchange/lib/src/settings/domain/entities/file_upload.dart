/// Entity representing a file to be uploaded
class FileToUpload {
  final String fileName;
  final List<int> bytes;
  final int sizeInBytes;

  const FileToUpload({
    required this.fileName,
    required this.bytes,
    required this.sizeInBytes,
  });

  /// Maximum file size in bytes (10MB)
  static const int maxFileSizeBytes = 10 * 1024 * 1024;

  /// Maximum number of files that can be uploaded
  static const int maxFileCount = 1;

  /// Allowed file extensions
  static const List<String> allowedExtensions = [
    'pdf',
    'jpg',
    'jpeg',
    'png',
    'gif',
    'heic',
  ];

  bool get isValidSize => sizeInBytes <= maxFileSizeBytes;

  String get extension {
    final parts = fileName.split('.');
    if (parts.length > 1) {
      return parts.last.toLowerCase();
    }
    return '';
  }

  bool get hasValidExtension => allowedExtensions.contains(extension);
}
