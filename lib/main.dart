import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';
import 'control_screen.dart'; // Dusri file ko import kiya

void main() {
  runApp(const MaterialApp(home: HomePage()));
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // Bluetooth devices ki list store karne ke liye
  List<BluetoothDiscoveryResult> results = [];
  bool isScanning = false;

  @override
  void initState() {
    super.initState();
    _checkPermissions();
  }

  // Permissions maangne ka logic (Android 12+ ke liye zaroori)
  void _checkPermissions() async {
    await [
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.location,
    ].request();
  }

  // Scan shuru karne ka function
  void startScan() {
    setState(() {
      isScanning = true;
      results.clear(); // Purani list saaf karo
    });

    FlutterBluetoothSerial.instance
        .startDiscovery()
        .listen((r) {
          setState(() {
            // Duplicate devices ko hatane ka logic
            final existingIndex = results.indexWhere(
              (element) => element.device.address == r.device.address,
            );
            if (existingIndex >= 0) {
              results[existingIndex] = r;
            } else {
              results.add(r);
            }
          });
        })
        .onDone(() {
          setState(() {
            isScanning = false;
          });
        });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Find ESP32")),
      body: Column(
        children: [
          ElevatedButton(
            onPressed: isScanning ? null : startScan,
            child: Text(isScanning ? "Scanning..." : "Scan Devices"),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: results.length,
              itemBuilder: (context, index) {
                final device = results[index].device;
                return ListTile(
                  title: Text(device.name ?? "Unknown Device"),
                  subtitle: Text(device.address),
                  trailing: ElevatedButton(
                    child: const Text("Connect"),
                    onPressed: () {
                      // Jab connect dabaya, toh Control Screen par bhejo
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => ControlScreen(device: device),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
