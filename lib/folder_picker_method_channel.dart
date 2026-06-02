import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:folder_picker/folder_picker.dart';

import 'folder_picker_platform_interface.dart';

/// An implementation of [FolderPickerPlatform] that uses method channels.
class MethodChannelFolderPicker extends FolderPickerPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('folder_picker');

  BasicMessageChannel<Object?> _binaryChannelFor(String id) =>
      BasicMessageChannel<Object?>(
        'folder_picker/file_stream/$id',
        StandardMessageCodec(),
      );

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>(
      'getPlatformVersion',
    );
    return version;
  }

  @override
  Future<FolderPickerDirectory?> requestPermissionDirectory() async {
    final directory = await methodChannel.invokeMethod<Map<dynamic, dynamic>?>(
      'requestPermissionDirectory',
    );
    if (directory == null) {
      return null;
    }
    return _FolderPickerDirectoryAndroid(
      permissions: directory["permissions"],
      uri: directory["uri"],
      name: directory["name"],
      length: directory["length"],
      androidPlugin: this,
    );
  }

  @override
  Future<FolderPickerDirectory?> getDirectoryFromUri(String uri) async {
    final directory = await methodChannel.invokeMethod<Map<dynamic, dynamic>>(
      'getDirectoryFromUri',
      {"uri": uri},
    );
    if (directory == null) {
      return null;
    }
    return _FolderPickerDirectoryAndroid(
      permissions: directory["permissions"],
      uri: directory["uri"],
      name: directory["name"],
      length: directory["length"],
      androidPlugin: this,
    );
  }

  @override
  Future<FolderPickerDirectory> moveFileToUri(
    String sandboxFile,
    String uriFolder,
    String filename,
  ) async {
    var file = await methodChannel.invokeMethod<Map<dynamic, dynamic>?>(
      "moveFileToUri",
      {"sandboxFile": sandboxFile, "uriFolder": uriFolder, "filename": filename},
    );
    if (file == null) {
      throw FolderPickerException("Unable to move file");
    }
    return _FolderPickerDirectoryAndroid(
      permissions: file["permissions"],
      uri: file["uri"],
      name: file["name"],
      length: file["length"],
      androidPlugin: this,
    );
  }

  Future<_FolderPickerDirectoryAndroid?> _createFile({
    required String nameFile,
    required String uriFolder,
    String mimeType = "application/octet-stream",
  }) async {
    final file = await methodChannel.invokeMethod<Map<dynamic, dynamic>?>(
      "createFile",
      {"nameFile": nameFile, "uriFolder": uriFolder, "mimeType": mimeType},
    );
    if (file == null) {
      return null;
    }
    return _FolderPickerDirectoryAndroid(
      permissions: file["permissions"],
      uri: file["uri"],
      name: file["name"],
      length: file["length"],
      androidPlugin: this,
    );
  }

  Future<_FolderPickerDirectoryAndroid?> _createDirectory({
    required String nameDirectory,
    required String uri,
  }) async {
    final directory = await methodChannel.invokeMethod<Map<dynamic, dynamic>?>(
      "createDirectory",
      {"uriFolder": uri, "nameDirectory": nameDirectory},
    );
    if (directory == null) {
      return null;
    }
    return _FolderPickerDirectoryAndroid(
      permissions: directory["permissions"],
      uri: directory["uri"],
      name: directory["name"],
      length: directory["length"],
      androidPlugin: this,
    );
  }

  Future<bool> _delete(String uri) async {
    final ret = await methodChannel.invokeMethod<bool?>("deleteDirectory", {
      "uri": uri,
    });
    return ret ?? false;
  }

  Future<List<_FolderPickerDirectoryAndroid>?> _listDirectories(
    String uri,
  ) async {
    final list = await methodChannel.invokeMethod<List<dynamic>>(
      "listDirectories",
      {"uri": uri},
    );
    if (list == null) {
      return null;
    }
    return list
        .map<_FolderPickerDirectoryAndroid>(
          (e) => _FolderPickerDirectoryAndroid(
            permissions: e["permissions"],
            uri: e["uri"],
            name: e["name"],
            length: e["length"],
            androidPlugin: this,
          ),
        )
        .toList();
  }

  Future<String?> _startWrite(String uri) async {
    final id = await methodChannel.invokeMethod<String?>("startWrite", {
      "uri": uri,
    });
    return id;
  }

  Future<void> _endWrite(String id) async {
    await methodChannel.invokeMethod('endWrite', {"id": id});
  }

  Future<String?> _startRead(String uri) async {
    final id = await methodChannel.invokeMethod<String?>("startRead", {
      "uri": uri,
    });
    return id;
  }

  Future<void> _endRead(String id) async {
    await methodChannel.invokeMethod('endRead', {"id": id});
  }

  Future<int?> _getSize(String id) async {
    final size = await methodChannel.invokeMethod<int?>("getSize", {
      "id": id,
    });
    return size;
  }

  Future<void> _writeStreamToFile(
    String uriDestination,
    Stream<List<int>> stream,
  ) async {
    final id = await _startWrite(uriDestination);
    if (id == null) {
      throw Exception(
        "Unable to create communication channel for $uriDestination",
      );
    }
    final channel = _binaryChannelFor(id);
    final completer = Completer<void>();
    late final StreamSubscription<List<int>> sub;
    sub = stream.listen(
      (chunk) async {
        try {
          final ret = await channel.send(chunk);
          //if ret is null, the channel was closed or the stream was canceled
          if (ret == null) {
            await sub.cancel();
          }
        } catch (e, st) {
          await sub.cancel();
          if (!completer.isCompleted) {
            completer.completeError(e, st);
          }
        }
      },
      onError: (e, st) async {
        await sub.cancel();
        if (!completer.isCompleted) {
          completer.completeError(e, st);
        }
      },
      onDone: () async {
        await sub.cancel();
        try {
          await _endWrite(id);
          if (!completer.isCompleted) {
            completer.complete();
          }
        } catch (e, st) {
          if (!completer.isCompleted) {
            completer.completeError(e, st);
          }
        }
      },
      cancelOnError: true,
    );
    return completer.future;
  }
}

class _FolderPickerDirectoryAndroid implements FolderPickerDirectory {
  static const int permissionsRead = 1 << 0;
  static const int permissionsWrite = 1 << 1;
  static const int permissionsDirectory = 1 << 2;

  final MethodChannelFolderPicker androidPlugin;

  final int permissions;
  @override
  final String uri;

  final int length;

  @override
  final String name;
  _FolderPickerDirectoryAndroid({
    required this.permissions,
    required this.uri,
    required this.name,
    required this.length,
    required this.androidPlugin,
  });

  @override
  Future<FolderPickerDirectory> createDirectory(String nameDirectory) async {
    var directory = await androidPlugin._createDirectory(
      nameDirectory: nameDirectory,
      uri: uri,
    );
    if (directory == null) {
      throw FolderPickerException("Unable to create directory $nameDirectory");
    }
    return directory;
  }

  @override
  Future<FolderPickerDirectory> createFile(
    String nameFile, {
    String mimeType = "application/octet-stream",
  }) async {
    var file = await androidPlugin._createFile(
      nameFile: nameFile,
      uriFolder: uri,
      mimeType: mimeType,
    );
    if (file == null) {
      throw FolderPickerException("Unable to create file $nameFile");
    }
    return file;
  }

  @override
  Future<List<FolderPickerDirectory>> listDirectories() async {
    var list = await androidPlugin._listDirectories(uri);
    if (list == null) {
      throw FolderPickerException("Unable to list directories");
    }
    return list;
  }

  @override
  Future<void> delete() {
    return androidPlugin._delete(uri);
  }

  @override
  bool isDirectory() {
    return permissions & permissionsDirectory == permissionsDirectory;
  }

  @override
  bool isReadable() {
    return permissions & permissionsRead == permissionsRead;
  }

  @override
  bool isWritable() {
    return permissions & permissionsWrite == permissionsWrite;
  }

  @override
  Future<void> writeAsStream(Stream<List<int>> stream) async {
    await androidPlugin._writeStreamToFile(uri, stream);
  }

  @override
  _SAFSink openWrite({Encoding encoding = utf8}) {
    return _SAFSink(uri: uri, encoding: encoding, plugin: androidPlugin);
  }
  
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async {
    //TODO: implement open with mode
    var id = await androidPlugin._startRead(uri);
    if (id == null) {
      throw Exception("Unable to create communication channel for $uri");
    }
    return _SAFRandomAccessFile(uri: uri, plugin: androidPlugin, id: id);
  }

}

class _SAFSink implements IOSink {
  BasicMessageChannel<Object?>? _channel;
  final MethodChannelFolderPicker plugin;
  final String uri;
  final Completer<void> _done = Completer<void>();
  String? id;
  final List<List<int>> _bufferedData = [];

  @override
  late Encoding encoding;

  _SAFSink({required this.uri, required this.encoding, required this.plugin});

  @override
  void add(List<int> data) {
    _bufferedData.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future addStream(Stream<List<int>> stream) async {
    final done = Completer<void>();
    late StreamSubscription<List<int>> sub;
    sub = stream.listen(
      (event){
        sub.pause();
        add(event);
        flush().then((value) {
          sub.resume();
        },)
        .catchError((error){
          sub.cancel();
          addError(error);
        });
      },
      onError: (error, stackTrace){
        sub.cancel();
        addError(error);
      },
      onDone: (){
        sub.cancel();
        done.complete();
      },
      cancelOnError: true,
    );
    return done.future;
  }

  Future<void> _finish(Object? error) async {
    if (_done.isCompleted) {
      return;
    }
    if (error == null) {
      _done.complete();
    } else {
      _done.completeError(error);
    }
    if (id != null) {
      await plugin._endWrite(id!);
    }
    id = null;
    _channel = null;
  }

  @override
  Future<void> close() async {
    await _finish(null);
  }

  @override
  Future get done {
    return _done.future;
  }

  @override
  Future flush() async {
    if (_done.isCompleted) {
      throw StateError("IOSink is closed");
    }
    if (id == null) {
      id = await plugin._startWrite(uri);
      if (id == null) {
        throw Exception("Unable to create communication channel for $uri");
      }
      _channel = plugin._binaryChannelFor(id!);
    }
    for (var data in _bufferedData) {
      int? size = await _channel!.send(data) as int?;
      if (size == null) {
        var error = Exception("Unable to write data to $uri");
        await _finish(error);
        throw error;
      }
    }
    _bufferedData.clear();
  }

  @override
  void write(Object? object) {
    if (object is List<int>) {
      _bufferedData.add(object);
    } else {
      _bufferedData.add(encoding.encode(object.toString()));
    }
  }

  @override
  void writeAll(Iterable objects, [String separator = ""]) {
    for (int i = 0; i < objects.length; i++) {
      write(objects.elementAt(i));
      if (i < objects.length - 1) {
        write(separator);
      }
    }
  }

  @override
  void writeCharCode(int charCode) {
    write(String.fromCharCode(charCode));
  }

  @override
  void writeln([Object? object]) {
    if (object != null) {
      write(object);
    }
    write("\n");
  }
}

class _SAFRandomAccessFile implements RandomAccessFile {
  final String uri;
  final MethodChannelFolderPicker plugin;
  final String id;
  late final BasicMessageChannel<Object?> channel;
  int _currentPosition = 0;
  
  final Completer<void> _done = Completer<void>();
  _SAFRandomAccessFile({required this.uri, required this.plugin, required this.id}){
    channel = plugin._binaryChannelFor(id);
  }

  @override
  Future<RandomAccessFile> close() async {
    await _finish(null);
    return this;
  }

  Future<void> _finish(Object? error) async {
    if (_done.isCompleted) {
      return;
    }
    try{
      await plugin._endRead(id);
    }
    catch(e){
    }
    if (_done.isCompleted){
      return;
    }
    if (error == null) {
      _done.complete();
    } else {
      _done.completeError(error);
    }
    channel.setMessageHandler(null);
  }

  @override
  void closeSync() {
    // TODO: implement closeSync
  }

  @override
  Future<RandomAccessFile> flush() {
    // TODO: implement flush
    throw UnimplementedError();
  }

  @override
  void flushSync() {
    // TODO: implement flushSync
  }

  @override
  Future<int> length() async {
    var size = await plugin._getSize(id);
    if (size == null) {
      throw FolderPickerException("Unable to get size");
    }
    return size;
  }

  @override
  int lengthSync() {
    // TODO: implement lengthSync
    throw UnimplementedError();
  }

  @override
  Future<RandomAccessFile> lock([FileLock mode = FileLock.exclusive, int start = 0, int end = -1]) {
    // TODO: implement lock
    throw UnimplementedError();
  }

  @override
  void lockSync([FileLock mode = FileLock.exclusive, int start = 0, int end = -1]) {
    // TODO: implement lockSync
  }

  @override
  // TODO: implement path
  String get path => uri;

  @override
  Future<int> position() async{
    return _currentPosition;
  }

  @override
  int positionSync() {
    return _currentPosition;
  }

  @override
  Future<Uint8List> read(int count)async{
    final data = (await channel.send({
      "offset": _currentPosition,
      "length": count
    }) as List<int> ?);
    if (data == null) {
      return Uint8List(0);
    }
    _currentPosition += data.length;
    return Uint8List.fromList(data);
  }

  @override
  Future<int> readByte()async{
    final data = (await channel.send({
      "offset": _currentPosition,
      "length": 1
    }) as List<int> ?);
    if (data == null) {
      return -1;
    }
    _currentPosition += 1;
    return data[0];
  }

  @override
  int readByteSync() {
    // TODO: implement readByteSync
    throw UnimplementedError();
  }

  @override
  Future<int> readInto(List<int> buffer, [int start = 0, int? end]) async {
    final data = (await channel.send({
      "offset": _currentPosition,
      "length": end != null ? (end + 1) - start : buffer.length
    }) as List<int> ?);
    if (data == null) {
      throw FolderPickerException("Unable to read data: EOF");
    }
    buffer.setAll(start, data);
    _currentPosition += data.length;
    return data.length;
  }

  @override
  int readIntoSync(List<int> buffer, [int start = 0, int? end]) {
    // TODO: implement readIntoSync
    throw UnimplementedError();
  }

  @override
  Uint8List readSync(int count) {
    // TODO: implement readSync
    throw UnimplementedError();
  }

  @override
  Future<RandomAccessFile> setPosition(int position) async {
    _currentPosition = position;
    return this;
  }

  @override
  void setPositionSync(int position) {
    _currentPosition = position;
  }

  @override
  Future<RandomAccessFile> truncate(int length) {
    // TODO: implement truncate
    throw UnimplementedError();
  }

  @override
  void truncateSync(int length) {
    // TODO: implement truncateSync
  }

  @override
  Future<RandomAccessFile> unlock([int start = 0, int end = -1]) {
    // TODO: implement unlock
    throw UnimplementedError();
  }

  @override
  void unlockSync([int start = 0, int end = -1]) {
    // TODO: implement unlockSync
  }

  @override
  Future<RandomAccessFile> writeByte(int value) {
    // TODO: implement writeByte
    throw UnimplementedError();
  }

  @override
  int writeByteSync(int value) {
    // TODO: implement writeByteSync
    throw UnimplementedError();
  }

  @override
  Future<RandomAccessFile> writeFrom(List<int> buffer, [int start = 0, int? end]) {
    // TODO: implement writeFrom
    throw UnimplementedError();
  }

  @override
  void writeFromSync(List<int> buffer, [int start = 0, int? end]) {
    // TODO: implement writeFromSync
  }

  @override
  Future<RandomAccessFile> writeString(String string, {Encoding encoding = utf8}) {
    // TODO: implement writeString
    throw UnimplementedError();
  }

  @override
  void writeStringSync(String string, {Encoding encoding = utf8}) {
    // TODO: implement writeStringSync
  }
  
}