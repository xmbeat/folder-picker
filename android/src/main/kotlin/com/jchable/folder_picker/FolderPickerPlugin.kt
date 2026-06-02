package com.jchable.folder_picker

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import android.app.Activity
import android.content.ContentResolver
import android.net.Uri
import android.content.Intent
import android.provider.DocumentsContract
import android.database.Cursor
import android.os.ParcelFileDescriptor
import androidx.documentfile.provider.DocumentFile
import java.io.PipedInputStream
import java.io.PipedOutputStream
import java.io.OutputStream
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.collections.mutableMapOf
import io.flutter.plugin.common.BasicMessageChannel
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.StandardMessageCodec

import java.nio.ByteBuffer
import java.util.concurrent.TimeUnit
import java.io.IOException
import java.io.FileInputStream
import java.nio.ByteOrder
import java.io.File
import java.io.FileDescriptor
import java.io.InputStream
import java.nio.channels.FileChannel
import java.util.ArrayList

/** FolderPickerPlugin */
class FolderPickerPlugin :
    FlutterPlugin,
    MethodCallHandler, ActivityAware {
    // The MethodChannel that will the communication between Flutter and native Android
    //
    // This local reference serves to register the plugin with the Flutter Engine and unregister it
    // when the Flutter Engine is detached from the Activity
    private lateinit var channel: MethodChannel

    private var activity: Activity? = null
    private var pendingResult: Result? = null
    private var messenger: BinaryMessenger? = null    // setear en onAttachedToEngine(binding)
    private val writeStreams = ConcurrentHashMap<String, InnerWriteStream>()
    private val readDescriptors = ConcurrentHashMap<String, InnerFileDescriptor>()

    companion object {
        const val PERMISSION_READ = 1 shl 0
        const val PERMISSION_WRITE = 1 shl 1
        const val PERMISSION_DIRECTORY = 1 shl 2
    }
    class InnerFileDescriptor(private val descriptor: ParcelFileDescriptor, private val channel: FileChannel,
                              private val executorService: ExecutorService, private val outputChannel: BasicMessageChannel<Any?>){
        val fileDescriptor: ParcelFileDescriptor = descriptor
        val fileChannel: FileChannel = channel
        val executor: ExecutorService = executorService
        val outChannel: BasicMessageChannel<Any?> = outputChannel
        fun close(){
            outChannel.setMessageHandler(null)
            executor.shutdown()
            try{
                if (!executor.awaitTermination(5, TimeUnit.SECONDS)){
                    executor.shutdownNow()
                }
            }
            catch(e: InterruptedException){
                executor.shutdownNow()
                Thread.currentThread().interrupt()
            }
            try{
                fileChannel.close()
                fileDescriptor.close()
            }
            catch(e: IOException){
                // fallamos el cierre, pero igual removemos recursos
            }
        }
    }

    class InnerWriteStream(private val stream: OutputStream, private val executorService: ExecutorService,
                            private val inputChannel: BasicMessageChannel<Any?>){
        val outputStream: OutputStream = stream
        val executor: ExecutorService = executorService
        val inChannel: BasicMessageChannel<Any?> = inputChannel
        fun close(){
            inChannel.setMessageHandler(null)
            executor.shutdown()
            try {
                if (!executor.awaitTermination(5, TimeUnit.SECONDS)) {
                    executor.shutdownNow()
                }
            } catch (ie: InterruptedException) {
                executor.shutdownNow()
                Thread.currentThread().interrupt()
            }

            try {
                synchronized(outputStream) { outputStream.close() }
            } catch (e: IOException) {
                // fallamos el cierre, pero igual removemos recursos
            }
        }
    }


    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        messenger = flutterPluginBinding.binaryMessenger
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "folder_picker")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(
        call: MethodCall,
        result: Result
    ) {
        if (call.method == "getPlatformVersion") {
            result.success("Android ${android.os.Build.VERSION.RELEASE}")
        } 
        else if (call.method == "requestPermissionDirectory") {
            if (pendingResult != null){
                result.error("PENDING_RESULT", "There is already a pending result", null)
                return
            }
            pendingResult = result
            requestPermisionDirectory()
        }
        else if (call.method == "getDirectoryFromUri") {
            val uri = call.argument<String>("uri")!!
            getDirectoryFromUri(uri, result)
        }
        else if (call.method == "createFile"){
            val uri = call.argument<String>("uriFolder")!!
            val name = call.argument<String>("nameFile")!!
            val mimeType = call.argument<String>("mimeType")!!
            createFile(uri, name, mimeType, result)
        }
        else if (call.method == "createDirectory"){
            val uri = call.argument<String>("uriFolder")!!
            val name = call.argument<String>("nameDirectory")!!
            createDirectory(uri, name, result)
        }
        else if (call.method == "deleteDirectory"){
            val uri = call.argument<String>("uri")!!
            deleteDirectory(uri, result)
        }
        else if (call.method == "listDirectories"){
            val uri = call.argument<String>("uri")!!
            listDirectories(uri, result)
        }
        else if (call.method == "startRead"){
            val uri = call.argument<String>("uri")!!
            startRead(uri, result)
        }
        else if (call.method == "endRead"){
            val id = call.argument<String>("id")!!
            endRead(id, result)
        }
        else if (call.method == "getSize"){
            val id = call.argument<String>("id")!!
            getSize(id, result)
        }
        else if (call.method == "startWrite"){
            val uri = call.argument<String>("uri")!!
            startWrite(uri, result)
        }
        else if (call.method == "endWrite"){
            val id = call.argument<String>("id")!!
            endWrite(id, result)
        }
        else if(call.method == "moveFileToUri"){
            val sandboxFile = call.argument<String>("sandboxFile")!!
            val uriFolder = call.argument<String>("uriFolder")!!
            val filename = call.argument<String>("filename")!!
            moveFileToUri(sandboxFile, uriFolder, filename, result)
        }
        else {
            result.notImplemented()
        }
    }

    fun moveFileToUri(sandboxFile: String, uriFolder: String, filename: String, result: Result) {
        try {
            val inputFile = File(sandboxFile)
            if (!inputFile.exists()) {
                result.error("NOT_FOUND", "Input file not found", null)
                return
            }

            val folder = DocumentFile.fromTreeUri(activity!!, Uri.parse(uriFolder))
            if (folder == null || !folder.isDirectory) {
                result.error("INVALID_URI", "Folder is invalid", null)
                return
            }

            val dest = folder.createFile("application/octet-stream", filename)
            if (dest == null) {
                result.error("CREATE_FAIL", "Failed to create destination file", null)
                return
            }

            activity!!.contentResolver.openOutputStream(dest.uri)?.use { output ->
                FileInputStream(inputFile).use { input ->
                    input.copyTo(output)
                }
            }

            inputFile.delete()
            result.success(mapOf(
                "uri" to dest.getUri().toString(),
                "name" to dest.getName(),
                "length" to dest.length(),
                "permissions" to (PERMISSION_READ or PERMISSION_WRITE)
            ))
        } catch (e: Exception) {
            result.error("MOVE_FAIL", e.message, null)
        }
    }


    fun startWrite(uriString: String, result: Result): String? {
        if (messenger == null){
            result.error("MESSENGER_NULL", "BinaryMessenger is null", null)
            return null
        }
        if (activity == null){
            result.error("ACTIVITY_NULL", "Activity is null", null)
            return null
        }
        val id = UUID.randomUUID().toString()
        val uri = Uri.parse(uriString)
        val os = try {
            activity!!.contentResolver.openOutputStream(uri)
        } catch (e: Exception) {
            result.error("OPEN_FAIL", e.message, null)
            return null
        }
        if (os == null) {
            result.error("OPEN_FAIL", "OutputStream is null", null)
            return null
        }

        val exec: ExecutorService = Executors.newSingleThreadExecutor()
        // registrar BasicMessageChannel para recibir chunks binarios (ByteBuffer)
        val bm = BasicMessageChannel<Any?>(messenger!!, "folder_picker/file_stream/$id", StandardMessageCodec.INSTANCE)
        bm.setMessageHandler { chunk, reply ->
            val data: ByteArray?;
            if (chunk is ArrayList<*>){
                data = ByteArray(chunk.size){
                    i->((chunk[i] as Number).toInt() and 0xff).toByte()
                }
            }
            else if (chunk is ByteArray){
                data = chunk
            }
            else{
                reply.reply(null)
                return@setMessageHandler
            }
            // ejecutar escritura en el hilo IO del archivo
            exec.execute {
                try {
                    synchronized(os) { os.write(data) } // evitar races
                    reply.reply(data.size) // ack
                } catch (ex: Exception) {
                    reply.reply(null)
                }
            }
        }

        writeStreams[id] = InnerWriteStream(os, exec, bm)

        result.success(id)
        return id
    }

    fun endWrite(id: String, result: Result) {
        try {
            val writeStream = writeStreams[id]
            if (writeStream == null){
                result.error("NOT_FOUND", "Write stream not found", null)
                return
            }
            writeStreams.remove(id)
            writeStream.close()
            result.success(true)
        } catch (e: Exception) {
            result.error("END_FAIL", e.message, null)
        }
    }

    fun getSize(id: String, result: Result){
        val readerDescriptor = readDescriptors[id]
        if (readerDescriptor == null) {
            result.error("NOT_FOUND", "Read descriptor not found", null)
            return
        }
        result.success(readerDescriptor.fileChannel.size())
    }

    fun startRead(uriString: String, result: Result): String? {
        if (messenger == null){
            result.error("MESSENGER_NULL", "BinaryMessenger is null", null)
            return null
        }
        if (activity == null){
            result.error("ACTIVITY_NULL", "Activity is null", null)
            return null
        }
        val uri = Uri.parse(uriString)
        val pfd = activity!!.contentResolver.openFileDescriptor(uri, "r" )
        if (pfd == null){
            result.error("OPEN_FAIL", "FileDescriptor is null", null)
            return null
        }
        val fileChannel = FileInputStream(pfd.fileDescriptor).channel
        val id = UUID.randomUUID().toString()
        val exec: ExecutorService = Executors.newSingleThreadExecutor()
        val bm = BasicMessageChannel<Any?>(messenger!!, "folder_picker/file_stream/$id", StandardMessageCodec.INSTANCE)
        bm.setMessageHandler{ message, reply ->
            if (message !is Map<*, *>){
                reply.reply(null)
                return@setMessageHandler
            }
            val offset = (message["offset"] as? Number)?.toInt() ?: run{
                reply.reply(null)
                return@setMessageHandler
            }
            val length = (message["length"] as? Number)?.toInt() ?: run{
                reply.reply(null)
                return@setMessageHandler
            }
            if (exec.isShutdown()){
                reply.reply(null)
                return@setMessageHandler
            }
            exec.execute {
                try {
                    val buffer = ByteBuffer.allocate(length)
                    synchronized(fileChannel) {
                        fileChannel.position(offset.toLong())
                        val readBytes = fileChannel.read(buffer)
                        if (readBytes <= 0) {
                            reply.reply(null)
                            return@execute
                        }
                        val data = ByteArray(buffer.position())
                        buffer.flip()
                        buffer.get(data)
                        reply.reply(data)
                    }
                } catch (e: Exception) {
                    reply.reply(null)
                }
            }
        }
        readDescriptors[id] = InnerFileDescriptor(pfd, fileChannel, exec, bm)
        result.success(id)
        return id
    }
    fun endRead(id: String, result: Result) {
        try{
            val readDescriptor = readDescriptors[id]
            if (readDescriptor == null) {
                result.error("NOT_FOUND", "Read descriptor not found", null)
                return
            }
            readDescriptors.remove(id)
            readDescriptor.close()
            result.success(true)
        }
        catch(e: Exception){
            result.error("END_FAIL", e.message, null)
        }
    }

    private fun requestPermisionDirectory(){
        if (this.activity == null){
            pendingResult?.error("ACTIVITY_NULL", "Activity is null", null)
            pendingResult = null
            return
        }
        try{
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            this.activity!!.startActivityForResult(intent, 1)
        }
        catch(e: Exception){
            pendingResult?.error("ERROR", e.toString(), null)
            pendingResult = null
        }
    }

    private fun getDirectoryFromUri(uri: String, result: Result){
        val uri = Uri.parse(uri)
        var document = DocumentFile.fromTreeUri(activity!!, uri)
        if (document == null){
            result.error("INVALID_URI", "Invalid uri", null)
            return
        }
        val permissionRead = 1 shl 0
        val permissionWrite = 1 shl 1
        val permissionDirectory = 1 shl 2
        var permissions = 0
        if (document.isDirectory){
            permissions = permissionDirectory
        }
        if (document.canRead()){
            permissions = permissions or permissionRead
        }
        if (document.canWrite()){
            permissions = permissions or permissionWrite
        }
        result.success(mapOf(
            "uri" to uri.toString(),
            "name" to document.getName(),
            "length" to document.length(),
            "permissions" to permissions
        ))
    }

    private fun createFile(uri: String, name: String, mimeType: String, result: Result){
        val uri = Uri.parse(uri)
        var document = DocumentFile.fromTreeUri(activity!!, uri)
        if (document == null){
            result.error("INVALID_URI", "Invalid uri", null)
            return
        }
        if (!document.isDirectory){
            result.error("INVALID_URI", "Uri is not a directory", null)
            return
        }
        val dest = document.createFile(mimeType, name)
        if (dest == null){
            result.error("CREATE_FAIL", "Failed to create file", null)
            return
        }
        result.success(mapOf(
            "uri" to dest.getUri().toString(),
            "name" to dest.getName(),
            "length" to dest.length(),
            "permissions" to (PERMISSION_READ or PERMISSION_WRITE)
        ))
    } 

    private fun createDirectory(uri: String, name: String, result: Result){
        val uri = Uri.parse(uri)
        var document = DocumentFile.fromSingleUri(activity!!, uri)
        if (document == null){
            result.error("INVALID_URI", "Invalid uri", null)
            return
        }
        if (!document.isDirectory){
            result.error("INVALID_URI", "Uri is not a directory", null)
            return
        }
        val dest = document.createDirectory(name)
        if (dest == null){
            result.error("CREATE_FAIL", "Failed to create directory", null)
            return
        }
        result.success(mapOf(
            "uri" to dest.uri.toString(),
            "name" to dest.getName(),
            "length" to dest.length(),
            "permissions" to (PERMISSION_READ or PERMISSION_WRITE or PERMISSION_DIRECTORY)
        ))
    }

    private fun deleteDirectory(uri: String, result: Result){
        val uri = Uri.parse(uri)
        var document = DocumentFile.fromSingleUri(activity!!, uri)
        if (document == null){
            result.error("INVALID_URI", "Invalid uri", null)
            return
        }
        result.success(document.delete())
    }

    private fun listDirectories(uri: String, result: Result){
        val uri = Uri.parse(uri)
        var document = DocumentFile.fromTreeUri(activity!!, uri)
        if (document == null){
            result.error("INVALID_URI", "Invalid uri", null)
            return
        }
        if (!document.isDirectory){
            result.error("INVALID_URI", "Uri is not a directory", null)
            return
        }
        val list = document.listFiles()
        val listFiles = mutableListOf<Map<String, Any?>>()
        for (file in list){
            var permissions = 0
            if (file.canRead()){
                permissions = permissions or PERMISSION_READ
            }
            if (file.canWrite()){
                permissions = permissions or PERMISSION_WRITE
            }
            if (file.isDirectory){
                permissions = permissions or PERMISSION_DIRECTORY
            }
            listFiles.add(mapOf(
                "uri" to file.getUri().toString(),
                "name" to file.getName(),
                "length" to file.length(),
                "permissions" to permissions
            ))
        }
        result.success(listFiles)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        readDescriptors.forEach{entry ->
            entry.value.close()
        }
        readDescriptors.clear()
        writeStreams.forEach{ entry->
            entry.value.close()
        }
        messenger = null
        channel.setMethodCallHandler(null)
    }

   
    private fun handleActivityResult(requestCode: Int, data: Intent?){
        if (requestCode == 1) {
            var uri = data?.data
            if (uri != null){
                activity?.contentResolver?.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )
                val directory = DocumentFile.fromTreeUri(activity!!, uri)
                if (directory == null){
                    pendingResult?.success(null)
                    return
                }
                pendingResult?.success(mapOf(
                    "uri" to uri.toString(),
                    "name" to directory.getName(),
                    "length" to directory.length(),
                    "permissions" to (PERMISSION_READ or PERMISSION_WRITE or PERMISSION_DIRECTORY)
                ))
            }
            else{
                pendingResult?.success(null)
            }
            pendingResult = null
        }
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        println("onAttachedToActivity")
        activity = binding.activity
        binding.addActivityResultListener{
            requestCode, _, data ->
                handleActivityResult(requestCode, data)
                true
        }
    }
    override fun onDetachedFromActivity() {
        activity = null
        println("onDetachedFromActivity")
    }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onDetachedFromActivityForConfigChanges() { activity = null }

}
