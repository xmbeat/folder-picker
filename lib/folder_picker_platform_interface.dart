import 'package:folder_picker/folder_picker.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'folder_picker_method_channel.dart';

abstract class FolderPickerPlatform extends PlatformInterface {
  /// Constructs a FolderPickerPlatform.
  FolderPickerPlatform() : super(token: _token);

  static final Object _token = Object();

  static FolderPickerPlatform _instance = MethodChannelFolderPicker();

  /// The default instance of [FolderPickerPlatform] to use.
  ///
  /// Defaults to [MethodChannelFolderPicker].
  static FolderPickerPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [FolderPickerPlatform] when
  /// they register themselves.
  static set instance(FolderPickerPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }

  Future<FolderPickerDirectory?> requestPermissionDirectory() {
    throw UnimplementedError('requestPermissionDirectory() has not been implemented.');
  }

  Future<FolderPickerDirectory?> getDirectoryFromUri(String uri){
    throw UnimplementedError('getDirectoryFromUri() has not been implemented.');
  }

  Future<FolderPickerDirectory> moveFileToUri(String sandboxFile, String uriFolder, String filename ){
    throw UnimplementedError('moveFileToUri() has not been implemented.');
  }
}
