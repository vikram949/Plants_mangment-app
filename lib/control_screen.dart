import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';

class ControlScreen extends StatefulWidget {
  final BluetoothDevice device;
  const ControlScreen({super.key, required this.device});

  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> {
  BluetoothConnection? connection;

  // Data Variables
  String temp = "--";
  String hum = "--";
  bool isConnected = false;
  bool isMotorOn = false;

  // Humidity Switch
  bool isHumidifierOn = false;

  // Peltier Mode: 0=OFF, 1=HEAT, 2=COOL (ek saath dono nahi)
  int peltierMode = 0;

  // Auto Mode
  bool isAutoMode = false;
  double targetTemp = 25.0; // Default 25°C
  final TextEditingController _tempController = TextEditingController(
    text: "25",
  );

  // Auto Humidity Mode
  bool isAutoHumidity = false;
  double targetHum = 60.0;
  final TextEditingController _humController = TextEditingController(
    text: "60",
  );

  // --- RGB Variables ---
  double rValue = 0;
  double gValue = 0;
  double bValue = 0;

  // Throttling Logic
  DateTime lastSendTime = DateTime.now();

  String _buffer = "";

  @override
  void initState() {
    super.initState();
    _connectToDevice();
  }

  // --- 1. Connection Logic ---
  void _connectToDevice() async {
    try {
      connection = await BluetoothConnection.toAddress(widget.device.address);
      setState(() {
        isConnected = true;
      });

      connection!.input!.listen(_onDataReceived).onDone(() {
        if (mounted) {
          setState(() {
            isConnected = false;
          });
        }
      });
    } catch (e) {
      print("Error connecting: $e");
    }
  }

  // --- 2. Data Parsing Logic ---
  void _onDataReceived(Uint8List data) {
    String incomingStr = ascii.decode(data);
    _buffer += incomingStr;

    if (_buffer.contains('\n')) {
      List<String> lines = _buffer.split('\n');
      _buffer = lines.last;

      for (int i = 0; i < lines.length - 1; i++) {
        String cleanLine = lines[i].trim();
        _parseData(cleanLine);
      }
    }
  }

  void _parseData(String line) {
    if (line.contains(',')) {
      List<String> parts = line.split(',');
      if (parts.length >= 2) {
        setState(() {
          temp = parts[0];
          hum = parts[1];
        });
        // Auto mode: naya temperature aaya, check karo
        if (isAutoMode) {
          _runAutoLogic(double.tryParse(parts[0]) ?? 0.0);
        }
        // Auto humidity: naya humidity aaya, check karo
        if (isAutoHumidity) {
          _runAutoHumidityLogic(double.tryParse(parts[1]) ?? 0.0);
        }
      }
    }
  }

  // Auto Mode Logic
  // 0.5 degree tolerance taaki relay bar bar na palte
  void _runAutoLogic(double currentTemp) {
    if (currentTemp < targetTemp - 0.5) {
      // Thanda hai → garam karo
      if (peltierMode != 1) {
        setState(() => peltierMode = 1);
        _sendCommand("TOFF");
        Future.delayed(
          const Duration(milliseconds: 200),
          () => _sendCommand("THEAT"),
        );
      }
    } else if (currentTemp > targetTemp + 0.5) {
      // Garam hai → thanda karo
      if (peltierMode != 2) {
        setState(() => peltierMode = 2);
        _sendCommand("TOFF");
        Future.delayed(
          const Duration(milliseconds: 200),
          () => _sendCommand("TCOOL"),
        );
      }
    } else {
      // Ideal range
      if (peltierMode != 0) {
        setState(() => peltierMode = 0);
        _sendCommand("TOFF");
      }
    }
  }

  // --- 3. Send Command Logic ---
  void _sendCommand(String command) async {
    if (connection != null && connection!.isConnected) {
      connection!.output.add(ascii.encode("$command\n"));
      await connection!.output.allSent;
    }
  }

  // --- 4. Throttled Sender ---
  void _sendThrottled(String command) {
    DateTime now = DateTime.now();
    if (now.difference(lastSendTime).inMilliseconds > 100) {
      _sendCommand(command);
      lastSendTime = now;
    }
  }

  // Motor Toggle
  void _toggleMotor(bool value) {
    setState(() => isMotorOn = value);
    _sendCommand(value ? "M1" : "M0");
  }

  // Humidifier Toggle
  void _toggleHumidifier(bool value) {
    setState(() => isHumidifierOn = value);
    _sendCommand(value ? "HON" : "HOFF");
  }

  // Peltier Mode Change (Manual)
  // Auto mode mein manual buttons disabled rahenge
  void _setPeltierMode(int mode) {
    if (isAutoMode) return; // Auto mode mein manual nahi chalega
    if (mode == peltierMode) return;
    setState(() => peltierMode = mode);
    _sendCommand("TOFF");
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mode == 1) _sendCommand("THEAT");
      if (mode == 2) _sendCommand("TCOOL");
    });
  }

  // Auto Humidity Logic
  // 2% tolerance taaki relay bar bar na palte
  void _runAutoHumidityLogic(double currentHum) {
    if (currentHum < targetHum - 2.0) {
      // Humidity kam hai → humidifier ON
      if (!isHumidifierOn) {
        setState(() => isHumidifierOn = true);
        _sendCommand("HON");
      }
    } else if (currentHum >= targetHum) {
      // Target reach ho gaya → humidifier OFF
      if (isHumidifierOn) {
        setState(() => isHumidifierOn = false);
        _sendCommand("HOFF");
      }
    }
  }

  // Auto Mode Toggle
  void _toggleAutoMode(bool value) {
    setState(() {
      isAutoMode = value;
      if (!value) {
        peltierMode = 0;
        _sendCommand("TOFF");
      }
    });
  }

  // Auto Humidity Toggle
  void _toggleAutoHumidity(bool value) {
    setState(() {
      isAutoHumidity = value;
      if (!value) {
        isHumidifierOn = false;
        _sendCommand("HOFF");
      }
    });
  }

  @override
  void dispose() {
    connection?.dispose();
    _tempController.dispose();
    _humController.dispose();
    super.dispose();
  }

  // --- UI ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          widget.device.name ?? "Smart Controller",
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
      ),
      body: !isConnected
          ? const Center(
              child: CircularProgressIndicator(color: Colors.limeAccent),
            )
          : Padding(
              padding: const EdgeInsets.all(16.0),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Living Room",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 20),

                    // --- SENSOR CARDS ---
                    Row(
                      children: [
                        Expanded(
                          child: _buildSensorCard(
                            "Temp",
                            "$temp°C",
                            Icons.thermostat,
                            Colors.orangeAccent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildSensorCard(
                            "Humidity",
                            "$hum%",
                            Icons.water_drop,
                            Colors.cyanAccent,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    // --- MOTOR CARD ---
                    _buildToggleCard(
                      title: "Water Pump",
                      activeLabel: "ACTIVE",
                      inactiveLabel: "INACTIVE",
                      value: isMotorOn,
                      activeColor: Colors.limeAccent,
                      icon: Icons.water,
                      onChanged: _toggleMotor,
                    ),

                    const SizedBox(height: 16),

                    // --- HUMIDIFIER CARD ---
                    _buildToggleCard(
                      title: "Humidifier",
                      activeLabel: "RUNNING",
                      inactiveLabel: "OFF",
                      value: isHumidifierOn,
                      activeColor: Colors.cyanAccent,
                      icon: Icons.water_drop_outlined,
                      onChanged: isAutoHumidity ? (_) {} : _toggleHumidifier,
                    ),

                    const SizedBox(height: 12),

                    // --- AUTO HUMIDITY CARD ---
                    _buildAutoHumidityCard(),

                    const SizedBox(height: 20),

                    // --- AUTO TEMPERATURE CARD ---
                    _buildAutoTempCard(),

                    const SizedBox(height: 16),

                    // --- PELTIER CONTROL CARD ---
                    _buildPeltierCard(),

                    const SizedBox(height: 20),

                    // --- RGB SLIDERS ---
                    _buildRGBSlider(
                      label: "Red Light",
                      value: rValue,
                      bgColor: const Color(0xFFFFCDD2),
                      activeColor: Colors.red,
                      onChanged: (val) {
                        setState(() => rValue = val);
                        _sendThrottled("R${val.toInt()}");
                      },
                    ),
                    const SizedBox(height: 15),

                    _buildRGBSlider(
                      label: "Green Light",
                      value: gValue,
                      bgColor: const Color(0xFFC8E6C9),
                      activeColor: Colors.green,
                      onChanged: (val) {
                        setState(() => gValue = val);
                        _sendThrottled("G${val.toInt()}");
                      },
                    ),
                    const SizedBox(height: 15),

                    _buildRGBSlider(
                      label: "Blue Light",
                      value: bValue,
                      bgColor: const Color(0xFFBBDEFB),
                      activeColor: Colors.blue,
                      onChanged: (val) {
                        setState(() => bValue = val);
                        _sendThrottled("B${val.toInt()}");
                      },
                    ),

                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
    );
  }

  // ==========================================
  // AUTO HUMIDITY CARD
  // User target humidity set karta hai
  // System automatically humidifier ON/OFF karta hai
  // ==========================================
  Widget _buildAutoHumidityCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isAutoHumidity ? Colors.cyanAccent : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.water_drop,
                    color: isAutoHumidity ? Colors.cyanAccent : Colors.white30,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Auto Humidity",
                        style: TextStyle(color: Colors.white70, fontSize: 15),
                      ),
                      Text(
                        isAutoHumidity
                            ? "Target: ${targetHum.toStringAsFixed(1)}%"
                            : "Manual mode active",
                        style: TextStyle(
                          color: isAutoHumidity
                              ? Colors.cyanAccent
                              : Colors.white30,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Transform.scale(
                scale: 1.2,
                child: Switch(
                  value: isAutoHumidity,
                  activeColor: Colors.black,
                  activeTrackColor: Colors.cyanAccent,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor: Colors.grey,
                  onChanged: _toggleAutoHumidity,
                ),
              ),
            ],
          ),

          // Input field (sirf auto mode mein)
          if (isAutoHumidity) ...[
            const SizedBox(height: 16),
            const Divider(color: Colors.white12),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _humController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: const TextStyle(color: Colors.white, fontSize: 18),
                    decoration: InputDecoration(
                      hintText: "Target %",
                      hintStyle: const TextStyle(color: Colors.white30),
                      suffixText: "%",
                      suffixStyle: const TextStyle(color: Colors.cyanAccent),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.05),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.cyanAccent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: () {
                    double? val = double.tryParse(_humController.text);
                    if (val != null && val >= 10 && val <= 95) {
                      setState(() => targetHum = val);
                      double currentHumVal = double.tryParse(hum) ?? 0.0;
                      if (currentHumVal > 0)
                        _runAutoHumidityLogic(currentHumVal);
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Valid humidity 10–95% daalo"),
                          backgroundColor: Colors.redAccent,
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.cyanAccent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    "SET",
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Live status bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.04),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _autoStatusChip("Current", "$hum%", Colors.white70),
                  const Icon(
                    Icons.arrow_forward,
                    color: Colors.white24,
                    size: 16,
                  ),
                  _autoStatusChip(
                    "Target",
                    "${targetHum.toStringAsFixed(1)}%",
                    Colors.cyanAccent,
                  ),
                  const Icon(
                    Icons.arrow_forward,
                    color: Colors.white24,
                    size: 16,
                  ),
                  _autoStatusChip(
                    "Action",
                    isHumidifierOn ? "ON" : "OFF",
                    isHumidifierOn ? Colors.cyanAccent : Colors.white30,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // AUTO TEMPERATURE CARD
  // User target temp set karta hai
  // System automatically heat/cool decide karta hai
  // ==========================================
  Widget _buildAutoTempCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isAutoMode ? Colors.amberAccent : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.thermostat_auto,
                    color: isAutoMode ? Colors.amberAccent : Colors.white30,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Auto Temperature",
                        style: TextStyle(color: Colors.white70, fontSize: 15),
                      ),
                      Text(
                        isAutoMode
                            ? "Target: ${targetTemp.toStringAsFixed(1)}°C"
                            : "Manual mode active",
                        style: TextStyle(
                          color: isAutoMode
                              ? Colors.amberAccent
                              : Colors.white30,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              // Auto toggle switch
              Transform.scale(
                scale: 1.2,
                child: Switch(
                  value: isAutoMode,
                  activeColor: Colors.black,
                  activeTrackColor: Colors.amberAccent,
                  inactiveThumbColor: Colors.white,
                  inactiveTrackColor: Colors.grey,
                  onChanged: _toggleAutoMode,
                ),
              ),
            ],
          ),

          // Input field (sirf auto mode mein dikhega)
          if (isAutoMode) ...[
            const SizedBox(height: 16),
            const Divider(color: Colors.white12),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tempController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: const TextStyle(color: Colors.white, fontSize: 18),
                    decoration: InputDecoration(
                      hintText: "Target °C",
                      hintStyle: const TextStyle(color: Colors.white30),
                      suffixText: "°C",
                      suffixStyle: const TextStyle(color: Colors.amberAccent),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.05),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.amberAccent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: () {
                    double? val = double.tryParse(_tempController.text);
                    if (val != null && val > 0 && val < 60) {
                      setState(() => targetTemp = val);
                      // Turant auto logic chalao current temp ke saath
                      double currentTempVal = double.tryParse(temp) ?? 0.0;
                      if (currentTempVal > 0) _runAutoLogic(currentTempVal);
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Valid temperature 1–60°C daalo"),
                          backgroundColor: Colors.redAccent,
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amberAccent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    "SET",
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Live status bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.04),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _autoStatusChip("Current", "$temp°C", Colors.white70),
                  const Icon(
                    Icons.arrow_forward,
                    color: Colors.white24,
                    size: 16,
                  ),
                  _autoStatusChip(
                    "Target",
                    "${targetTemp.toStringAsFixed(1)}°C",
                    Colors.amberAccent,
                  ),
                  const Icon(
                    Icons.arrow_forward,
                    color: Colors.white24,
                    size: 16,
                  ),
                  _autoStatusChip(
                    "Action",
                    peltierMode == 1
                        ? "HEATING"
                        : peltierMode == 2
                        ? "COOLING"
                        : "IDLE",
                    peltierMode == 1
                        ? Colors.deepOrangeAccent
                        : peltierMode == 2
                        ? Colors.lightBlueAccent
                        : Colors.white30,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _autoStatusChip(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white30, fontSize: 11),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  // ==========================================
  // PELTIER CARD
  // 3 Buttons: OFF | HEAT | COOL
  // Ek saath dono active NAHI ho sakte
  // Auto mode mein buttons disabled rahenge
  // ==========================================
  Widget _buildPeltierCard() {
    Color activeColor = peltierMode == 1
        ? Colors.deepOrangeAccent
        : peltierMode == 2
        ? Colors.lightBlueAccent
        : Colors.white24;

    String statusText = peltierMode == 1
        ? "HEATING"
        : peltierMode == 2
        ? "COOLING"
        : "OFF";

    IconData statusIcon = peltierMode == 1
        ? Icons.local_fire_department
        : peltierMode == 2
        ? Icons.ac_unit
        : Icons.power_off_outlined;

    return Opacity(
      opacity: isAutoMode ? 0.4 : 1.0, // Auto mode mein dimmed
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: (!isAutoMode && peltierMode != 0)
                ? activeColor
                : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Icon(statusIcon, color: activeColor, size: 22),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          "Peltier Module",
                          style: TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        if (isAutoMode) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.amberAccent.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              "AUTO",
                              style: TextStyle(
                                color: Colors.amberAccent,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      isAutoMode ? statusText : statusText,
                      style: TextStyle(
                        color: activeColor,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Buttons Row
            Row(
              children: [
                Expanded(
                  child: _buildModeBtn(
                    label: "OFF",
                    icon: Icons.power_off_outlined,
                    isActive: peltierMode == 0,
                    color: Colors.white54,
                    onTap: () => _setPeltierMode(0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildModeBtn(
                    label: "HEAT",
                    icon: Icons.local_fire_department,
                    isActive: peltierMode == 1,
                    color: Colors.deepOrangeAccent,
                    onTap: () => _setPeltierMode(1),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildModeBtn(
                    label: "COOL",
                    icon: Icons.ac_unit,
                    isActive: peltierMode == 2,
                    color: Colors.lightBlueAccent,
                    onTap: () => _setPeltierMode(2),
                  ),
                ),
              ],
            ),

            if (isAutoMode) ...[
              const SizedBox(height: 10),
              const Text(
                "Manual control disabled in Auto mode",
                style: TextStyle(color: Colors.white24, fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildModeBtn({
    required String label,
    required IconData icon,
    required bool isActive,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isActive
              ? color.withOpacity(0.15)
              : Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isActive ? color : Colors.white12,
            width: isActive ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: isActive ? color : Colors.white24, size: 22),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                color: isActive ? color : Colors.white24,
                fontSize: 12,
                fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // REUSABLE TOGGLE CARD (Motor + Humidifier)
  // ==========================================
  Widget _buildToggleCard({
    required String title,
    required String activeLabel,
    required String inactiveLabel,
    required bool value,
    required Color activeColor,
    required IconData icon,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: value ? activeColor : Colors.transparent,
          width: 2,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, color: value ? activeColor : Colors.white30, size: 24),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value ? activeLabel : inactiveLabel,
                    style: TextStyle(
                      color: value ? activeColor : Colors.redAccent,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Transform.scale(
            scale: 1.3,
            child: Switch(
              value: value,
              activeColor: Colors.black,
              activeTrackColor: activeColor,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: Colors.grey,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // RGB SLIDER CARD
  // Slider 0 = R0 → ESP: 255-0=255 → LED OFF ✓
  // Slider 255 = R255 → ESP: 255-255=0 → LED Full ON ✓
  // ==========================================
  Widget _buildRGBSlider({
    required String label,
    required double value,
    required Color bgColor,
    required Color activeColor,
    required ValueChanged<double> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: Colors.black,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Icon(
                Icons.lightbulb,
                color: activeColor.withOpacity(value == 0 ? 0.3 : 0.8),
                size: 28,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(
                Icons.wb_sunny_outlined,
                size: 20,
                color: Colors.black,
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: activeColor,
                    inactiveTrackColor: Colors.black26,
                    thumbColor: value == 0 ? Colors.black38 : activeColor,
                    overlayColor: activeColor.withOpacity(0.2),
                  ),
                  child: Slider(
                    value: value,
                    min: 0,
                    max: 255,
                    divisions: 255,
                    onChanged: onChanged,
                  ),
                ),
              ),
              const Icon(Icons.wb_sunny, size: 25, color: Colors.black),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // SENSOR CARD
  // ==========================================
  Widget _buildSensorCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: 15),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            title,
            style: TextStyle(
              color: Colors.white.withOpacity(0.5),
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}
