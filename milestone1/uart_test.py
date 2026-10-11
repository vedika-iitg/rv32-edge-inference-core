"""Laptop-side test for Milestone 1.  Usage:  python uart_test.py COM5   (Linux: /dev/ttyUSB1)
Needs:  pip install pyserial"""
import sys, time
import serial
from serial.tools import list_ports

if len(sys.argv) < 2:
    print("Available ports:")
    for p in list_ports.comports():
        print("  ", p.device, "-", p.description)
    print("\nRun again with the port name, e.g.  python uart_test.py COM5")
    sys.exit(0)

ser = serial.Serial(sys.argv[1], 115200, bytesize=8, parity='N', stopbits=1, timeout=1)
ser.reset_input_buffer()
print("Press the CENTER button (BTNC) on the board within 10 seconds...")
ser.timeout = 10
data = ser.read(7)          # b'hello\r\n' is 7 bytes
ser.timeout = 1
print("Board said:", data)
print("hello test:", "OK  " if data == b"hello\r\n" else "FAIL")

for text in (b"ABC", b"Hello FPGA!", bytes(range(32, 127))):
    ser.reset_input_buffer()
    ser.write(text)
    time.sleep(0.3)
    echo = ser.read(len(text))
    print("OK  " if echo == text else "FAIL", "sent", len(text), "bytes, got", len(echo), "back")
ser.close()