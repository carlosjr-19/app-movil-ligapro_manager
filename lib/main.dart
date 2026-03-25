import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

// platform-specific implementations required by webview_flutter
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:gal/gal.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  // Asegura que Flutter esté listo antes de arrancar
  WidgetsFlutterBinding.ensureInitialized(); 
  runApp(const LigaProApp());
}

class LigaProApp extends StatelessWidget {
  const LigaProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LigaPro Manager',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        // Puedes cambiar esto al azul/dorado de tu marca
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1E3A8A)), 
        useMaterial3: true,
      ),
      home: const WebViewScreen(),
    );
  }
}

class WebViewScreen extends StatefulWidget {
  const WebViewScreen({super.key});

  @override
  State<WebViewScreen> createState() => _WebViewScreenState();
}

class _WebViewScreenState extends State<WebViewScreen> {
  late final WebViewController controller;
  bool isLoading = true;
  double loadingProgress = 0;

  Future<List<String>> _androidFilePicker(FileSelectorParams params) async {
    final picker = ImagePicker();
    
    // Mostramos un bottomSheet rápido para elegir cámara o galería
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (BuildContext context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text('Tomar Foto (Cámara)'),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: const Text('Elegir de la Galería'),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        );
      },
    );

    if (source == null) return []; // Cancelado

    final XFile? photo = await picker.pickImage(source: source);
    if (photo != null) {
      return [Uri.file(photo.path).toString()];
    }
    
    return [];
  }

  @override
  void initState() {
    super.initState();
    
    // Configuración del navegador incrustado
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted) // Vital para que funcione Tailwind y tus modales JS
      ..setBackgroundColor(const Color(0xFF1A2234)) // El color de fondo oscuro de tu web
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            setState(() {
              loadingProgress = progress / 100.0;
            });
          },
          onPageStarted: (String url) {
            setState(() { 
              isLoading = true; 
              loadingProgress = 0;
            });
          },
          onPageFinished: (String url) {
            setState(() { 
              isLoading = false; 
              loadingProgress = 1.0;
            });
          },
          onNavigationRequest: (NavigationRequest request) async {
            if (request.url.contains('/export')) {
              final uri = Uri.parse(request.url);
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..addJavaScriptChannel(
        'FlutterDownloader',
        onMessageReceived: (JavaScriptMessage message) async {
          try {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Procesando archivo... ⏳'), duration: Duration(seconds: 1)),
              );
            }
            
            final parts = message.message.split('|');
            if (parts.length != 2) throw Exception("Formato inválido");
            
            final fileName = parts[0];
            final base64String = parts[1].split(',').last; 
            
            Uint8List bytes = base64Decode(base64String);
            
            if (fileName.toLowerCase().endsWith('.png')) {
              await Gal.putImageBytes(bytes, name: fileName.replaceAll('.png', ''));
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('¡Imagen guardada en tu galería! 📸✅')),
                );
              }
            } else if (fileName.toLowerCase().endsWith('.pdf')) {
              final dir = await getTemporaryDirectory();
              final file = File('${dir.path}/$fileName');
              await file.writeAsBytes(bytes);
              
              await Share.shareXFiles([XFile(file.path)], text: 'Aquí tienes tu reporte de LigaPro Manager');
            }
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Error: $e ❌')),
              );
            }
          }
        },
      )
      // AQUÍ VA LA URL DE TU PROYECTO EN RAILWAY
      ..loadRequest(Uri.parse('https://ligapro-manager-production.up.railway.app/login')); 

    if (controller.platform is AndroidWebViewController) {
      (controller.platform as AndroidWebViewController)
          .setOnShowFileSelector(_androidFilePicker);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Usamos WillPopScope para que el botón de "Atrás" del celular 
    // regrese en la web y no cierre la app de golpe.
    return WillPopScope(
      onWillPop: () async {
        if (await controller.canGoBack()) {
          controller.goBack();
          return false;
        }
        return true;
      },
      child: Scaffold(
        // SafeArea evita que la web se monte sobre el notch o la barra de estado superior
        body: SafeArea(
          child: Stack(
            children: [
              WebViewWidget(controller: controller),
              
              // Progress Bar at the top
              if (loadingProgress > 0 && loadingProgress < 1.0)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(
                    value: loadingProgress,
                    backgroundColor: Colors.transparent,
                    color: Colors.blueAccent,
                    minHeight: 3,
                  ),
                ),

            ],
          ),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: () => controller.reload(),
          mini: true,
          backgroundColor: const Color(0xFF1E3A8A).withOpacity(0.8),
          child: const Icon(Icons.refresh, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}