import 'dart:io';

import 'package:flutter/material.dart';
import 'dart:async';

import 'package:folder_picker/folder_picker.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _folderPickerPlugin = FolderPicker();
  List<FolderPickerDirectory> _stackDirectories = [];
  @override
  void initState() {
    super.initState();
    _init();
  }

  // Platform messages are asynchronous, so we initialize in an async method.
  Future<void> _init() async {
    var directory = await _folderPickerPlugin.requestPermissionDirectory();
    if (directory != null){
      if (!mounted) return;
      setState(() {
        _stackDirectories.add(directory);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: const Text('Plugin example app'),
        ),
        body: Column(
          children: [
            SizedBox(
              height: 50,
              child: SingleChildScrollView(
                scrollDirection:  Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var directory in _stackDirectories)
                      ElevatedButton(
                        child: Text(directory.name),
                        onPressed: (){
                          var index = _stackDirectories.indexWhere((element) => element.uri == directory.uri);
                          setState(() {
                            _stackDirectories = _stackDirectories.sublist(0, index + 1);
                          });
                        }
                      )
                  ]
                ),
              ),
            ),
            Expanded(
              child: _stackDirectories.isEmpty
                ? const Text("Waiting for permission")
                : FutureBuilder(
                  future: _stackDirectories.last.listDirectories(),
                  builder: (context, snapshot) {
                    if (snapshot.hasData) {
                      return ListView.builder(
                        itemCount: snapshot.data!.length,
                        itemBuilder: (context, index) {
                          var directory = snapshot.data![index];
                          return ListTile(
                            title: Text(directory.name),
                            onTap: (){
                              if (directory.isDirectory()){
                                setState(() {
                                  _stackDirectories.add(directory);
                                });
                              }
                              else{
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => TextContentFileScreen(
                                      directory: directory,
                                    ),
                                  ),
                                );
                              }
                            },
                          );
                        },
                      );
                    } else if (snapshot.hasError) {
                      return Text("${snapshot.error}");
                    }
                    return const Center(child: CircularProgressIndicator());
                  },
                ),
            )
          ],
        ),
      ),
    );
  }
}

class TextContentFileScreen extends StatefulWidget {
  final FolderPickerDirectory directory;
  const TextContentFileScreen({super.key, required this.directory});

  @override
  State<TextContentFileScreen> createState() => _TextContentFileScreenState();
}

class _TextContentFileScreenState extends State<TextContentFileScreen> {
  RandomAccessFile? file;
  List<int>? data;
  StreamController<int>? streamController;
  Completer<void>? consumed;
  @override
  void initState() {
    super.initState();
    widget.directory.open().then((raf) async {
      streamController = StreamController<int>();
      late StreamSubscription<int> sub;
      sub = streamController!.stream.listen((e) async {
        print("received");
        setState(() {
          data?.add(e);
        });
        sub.pause();
        await Future.delayed(const Duration(milliseconds: 1000));
        sub.resume();
      });
      streamController!.onPause = (){
        consumed = Completer<void>();
        print("onPause");
      };
      streamController!.onResume = (){
        consumed?.complete();
        consumed = null;
        print("onResume");
      };
      while (true){
        print("readingByte");
        var byte = await raf.readByte();
        if (byte == -1){
          break;
        }
        streamController!.add(byte);
        await consumed?.future;
        print("consumed");
      }
    });
  }

  @override
  void dispose() {
    super.dispose();
    file?.close();
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.directory.name),
      ),
      body: data == null
        ? const Center(child: CircularProgressIndicator())
        : SingleChildScrollView(
          child: Text(String.fromCharCodes(data!)),
        ),
    );
  }
}