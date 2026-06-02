import 'package:flutter_test/flutter_test.dart';
import 'package:folder_picker/folder_picker.dart';
import 'package:folder_picker/folder_picker_platform_interface.dart';
import 'package:folder_picker/folder_picker_method_channel.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';



void main() {
  final FolderPickerPlatform initialPlatform = FolderPickerPlatform.instance;

  // test('$MethodChannelFolderPicker is the default instance', () {
  //   expect(initialPlatform, isInstanceOf<MethodChannelFolderPicker>());
  // });

  // test('getPlatformVersion', () async {
  //   FolderPicker folderPickerPlugin = FolderPicker();
  //   MockFolderPickerPlatform fakePlatform = MockFolderPickerPlatform();
  //   FolderPickerPlatform.instance = fakePlatform;

  //   expect(await folderPickerPlugin.getPlatformVersion(), '42');
  // });
}
