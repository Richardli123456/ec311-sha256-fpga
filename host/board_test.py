"""Send SHA-256 requests or test UART echo on the Nexys A7 at 115200 baud, 8N1."""

import argparse
import hashlib
import sys
from pathlib import Path

from sha256_reference import test_messages


BAUD = 115200
MAX_PAYLOAD = 65535


def write_request(port, data):
    # 8N1 costs ten wire bits per byte. Account for USB buffering and the
    # entire outbound transfer even if the driver returns early from write().
    timeout = 2.0 + 2 * len(data) * 10 / BAUD
    port.timeout = timeout
    port.write_timeout = timeout
    if port.write(data) != len(data):
        raise OSError("Incomplete UART write. Reset the board before retrying.")


def check_hash(port, message):
    if len(message) > MAX_PAYLOAD:
        raise ValueError(f"Message exceeds the {MAX_PAYLOAD}-byte UART frame limit.")
    frame = b"H" + len(message).to_bytes(2, "big") + message
    write_request(port, frame)
    reply = port.read_until(b"\n", size=66)
    expected = hashlib.sha256(message).hexdigest()
    if reply != expected.encode("ascii") + b"\r\n":
        raise ValueError(f"Expected {expected} plus CRLF, received {reply!r}.")
    return reply[:64].decode("ascii")


def test_suite(port):
    write_request(port, b"?")
    reply = port.read_until(b"\n", size=66)
    if reply != b"ERR\r\n":
        raise ValueError(f"Expected ERR plus CRLF for an unknown header, received {reply!r}.")
    print("PASS  Unknown header")
    count = 0
    for label, message in test_messages():
        try:
            digest = check_hash(port, message)
        except ValueError as error:
            raise ValueError(f"{label}: {error}") from error
        print(f"PASS  {label:<23} {digest}")
        count += 1
    print(f"PASS  {count} FPGA hashes verified against hashlib, plus the unknown-header check.")


def test_echo(port):
    # Echo mode bypasses framing; allow a full round trip before sending again.
    for value in range(256):
        sent = bytes([value])
        write_request(port, sent)
        received = port.read(1)
        if received != sent:
            raise ValueError(f"Echo expected {sent!r}, received {received!r}.")
    print("PASS  UART echoed all 256 byte values.")


def load_message(args):
    if args.text is not None:
        message = args.text.encode("utf-8")
    elif args.hex is not None:
        message = bytes.fromhex(args.hex)
    else:
        with args.file.open("rb") as source:
            message = source.read(MAX_PAYLOAD + 1)
    if len(message) > MAX_PAYLOAD:
        raise ValueError(f"Input exceeds the {MAX_PAYLOAD}-byte UART frame limit.")
    return message


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", required=True, help="board's USB UART, e.g. COM4")
    actions = parser.add_subparsers(dest="action", required=True)
    actions.add_parser("echo", help="test the board with echo mode selected")
    actions.add_parser("suite", help="verify normal hash mode against hashlib")
    single = actions.add_parser("hash", help="print a verified FPGA digest in normal mode")
    source = single.add_mutually_exclusive_group(required=True)
    source.add_argument("--text", help="UTF-8 text (no trailing newline added)")
    source.add_argument("--hex", help="payload bytes written as hexadecimal pairs")
    source.add_argument("--file", type=Path, help="file containing up to 65535 bytes")
    args = parser.parse_args()

    try:
        message = load_message(args) if args.action == "hash" else None
        try:
            import serial
        except ImportError:
            parser.exit(1, "Install PySerial with: python -m pip install pyserial\n")
        with serial.Serial(args.port, BAUD, timeout=2, write_timeout=2) as port:
            port.reset_input_buffer()
            if args.action == "echo":
                test_echo(port)
            elif args.action == "suite":
                test_suite(port)
            else:
                print(check_hash(port, message))
    except (OSError, ValueError) as error:
        print(f"FAIL  {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
