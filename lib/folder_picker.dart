// You have generated a new plugin project without specifying the `--platforms`
// flag. A plugin project with no platform support was generated. To add a
// platform, run `flutter create -t plugin --platforms <platforms> .` under the
// same directory. You can also find a detailed instruction on how to add
// platforms in the `pubspec.yaml` at
// https://flutter.dev/to/pubspec-plugin-platforms.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'folder_picker_platform_interface.dart';

class FolderPicker {
  Future<String?> getPlatformVersion() {
    return FolderPickerPlatform.instance.getPlatformVersion();
  }

  Future<FolderPickerDirectory?>requestPermissionDirectory(){
    return FolderPickerPlatform.instance.requestPermissionDirectory();
  }

  Future<FolderPickerDirectory?> getDirectoryFromUri(String uri){
    return FolderPickerPlatform.instance.getDirectoryFromUri(uri);
  }

  Future<FolderPickerDirectory> moveFileToUri(String sandboxFile, String uriFolder, String filename ){
    return FolderPickerPlatform.instance.moveFileToUri(sandboxFile, uriFolder, filename );
  }
}


abstract class FolderPickerDirectory{
  String get uri;
  String get name;
  bool isDirectory();
  bool isReadable();
  bool isWritable();
  int get length;
  Future<void> delete();

  Future<FolderPickerDirectory> createFile(String nameFile, {String mimeType = "application/octet-stream"});
  Future<FolderPickerDirectory> createDirectory(String nameDirectory);
  Future<List<FolderPickerDirectory>> listDirectories();
  IOSink openWrite({Encoding encoding = utf8});
  Future<void> writeAsStream(Stream<List<int>> stream);
  Future<RandomAccessFile> open({FileMode mode = FileMode.read});
}
class FolderPickerException implements Exception{
  String message;
  FolderPickerException(this.message);
  @override
  String toString() {
    return message;
  }
}
