#!/usr/bin/env python3
"""Simple serial monitor for the NeuroRV UART."""

import argparse
import sys


try:
    import serial
    from serial.tools import list_ports
except ImportError:
    serial = None
    list_ports = None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("port", nargs="?", help="serial port, e.g. COM3 or /dev/ttyUSB0")
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--list", action="store_true", help="list available serial ports")
    parser.add_argument("--send", metavar="TEXT", help="send text once, then continue listening")
    args = parser.parse_args()

    if args.list:
        if list_ports is None:
            parser.error("pyserial is required: python3 -m pip install pyserial")
        for port in list_ports.comports():
            print(f"{port.device}: {port.description}")
        return 0

    if serial is None:
        parser.error("pyserial is required: python3 -m pip install pyserial")
    if not args.port:
        parser.error("specify a serial port or use --list")

    try:
        with serial.Serial(args.port, args.baud, timeout=0.1) as ser:
            print(f"Listening on {args.port} at {args.baud} baud. Press Ctrl+C to stop.")
            if args.send is not None:
                ser.write(args.send.encode("utf-8"))
                ser.flush()

            while True:
                data = ser.read(256)
                if data:
                    sys.stdout.write(data.decode("utf-8", errors="replace"))
                    sys.stdout.flush()
    except KeyboardInterrupt:
        print("\nStopped.")
    except serial.SerialException as exc:
        print(f"Serial error: {exc}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
