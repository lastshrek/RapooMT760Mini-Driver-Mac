import Foundation
import IOKit
import IOKit.hid

// BLE 键盘 HID 探针：列出设备、抓取原始 Input Report、必要时发 Output/Feature Report。
// 用法：
//   bt_kb_probe                      抓 30 秒
//   bt_kb_probe 60                   抓 60 秒
//   bt_kb_probe 10 0c45 fefe         指定 VID/PID（十六进制）
//   bt_kb_probe send 2 ff            向 report ID 2 发 Output Report: ff
//   bt_kb_probe feature 2 ff         向 report ID 2 发 Feature Report: ff

struct Target {
    let vid: UInt32
    let pid: UInt32
}

func hex(_ bytes: UnsafeRawBufferPointer) -> String {
    bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
}

func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
}

func parseHex(_ s: String) -> [UInt8]? {
    var out: [UInt8] = []
    var cur = ""
    for ch in s.lowercased() {
        if ch.isHexDigit {
            cur.append(ch)
            if cur.count == 2 {
                out.append(UInt8(cur, radix: 16)!)
                cur = ""
            }
        }
    }
    return out.isEmpty ? nil : out
}

func number(_ s: String) -> UInt32? {
    if s.hasPrefix("0x") { return UInt32(s.dropFirst(2), radix: 16) }
    return UInt32(s)
}

let args = Array(CommandLine.arguments.dropFirst())
var mode = "watch"
var duration: TimeInterval = 30
var target = Target(vid: 0x0C45, pid: 0xFEFE)
var reportID: UInt32 = 0
var payload: [UInt8] = []

if let first = args.first, first == "send" || first == "feature" {
    mode = first
    if args.count >= 3, let rid = number(args[1]) { reportID = rid }
    if args.count >= 4, let bytes = parseHex(args[2...].joined()) { payload = bytes }
    if payload.isEmpty {
        print("用法: bt_kb_probe \(mode) <reportID> <hex bytes>")
        exit(2)
    }
} else if let first = args.first, let secs = Double(first) {
    duration = secs
}
if args.count >= 3, mode == "watch",
   let v = number(args[1]), let p = number(args[2]) {
    target = Target(vid: v, pid: p)
}

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
let matching: [String: Any] = [
    kIOHIDVendorIDKey as String: target.vid,
    kIOHIDProductIDKey as String: target.pid,
]
IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
if openResult != kIOReturnSuccess {
    print("!! IOHIDManagerOpen 失败: \(openResult)")
    exit(1)
}

guard let deviceSet = IOHIDManagerCopyDevices(manager) else {
    print("!! 没拿到设备集合")
    exit(1)
}
let count = CFSetGetCount(deviceSet)
var rawDevices = Array(repeating: UnsafeRawPointer?(nil), count: count)
CFSetGetValues(deviceSet, &rawDevices)
let devices = rawDevices.compactMap { $0 }.map { Unmanaged<IOHIDDevice>.fromOpaque($0).takeUnretainedValue() }

if devices.isEmpty {
    print("没有找到 VID=\(String(format: "%04x", target.vid)) PID=\(String(format: "%04x", target.pid)) 的 HID 设备")
    exit(1)
}

let start = Date()

func describe(_ dev: IOHIDDevice) -> String {
    func str(_ key: CFString) -> String {
        IOHIDDeviceGetProperty(dev, key) as? String ?? "-"
    }
    func num(_ key: CFString) -> UInt32 {
        (IOHIDDeviceGetProperty(dev, key) as? NSNumber)?.uint32Value ?? 0
    }
    return "\(str(kIOHIDProductKey as CFString)) pid=\(String(format: "%04x", num(kIOHIDProductIDKey as CFString))) "
        + "usagePage=\(String(format: "%04x", num(kIOHIDPrimaryUsagePageKey as CFString))) "
        + "usage=\(String(format: "%02x", num(kIOHIDPrimaryUsageKey as CFString))) "
        + "transport=\(str(kIOHIDTransportKey as CFString))"
}

for dev in devices {
    print("[dev] \(describe(dev))")
}

if mode != "watch" {
    var sent = 0
    for dev in devices {
        let result: IOReturn
        if mode == "send" {
            result = payload.withUnsafeBytes { buf in
                IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, Int(reportID),
                                     buf.baseAddress!.assumingMemoryBound(to: UInt8.self), buf.count)
            }
        } else {
            result = payload.withUnsafeBytes { buf in
                IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, Int(reportID),
                                     buf.baseAddress!.assumingMemoryBound(to: UInt8.self), buf.count)
            }
        }
        sent += 1
        print("[\(mode)] dev=\(describe(dev)) id=\(String(format: "%02x", reportID)) "
              + "data=\(hex(payload)) result=\(result)")
    }
    exit(sent == devices.count ? 0 : 1)
}

// 为每个设备维持一个接收缓冲区（生命周期必须跨越回调）
final class BufferBox {
    let buffer: UnsafeMutableBufferPointer<UInt8>
    init(size: Int) { buffer = UnsafeMutableBufferPointer.allocate(capacity: size) }
    deinit { buffer.deinitialize(); buffer.deallocate() }
}
var boxes: [BufferBox] = []

let inputCallback: IOHIDReportCallback = { context, result, device, type, reportID, report, length in
    guard result == kIOReturnSuccess else { return }
    let now = Date().timeIntervalSince(start)
    let buf = UnsafeRawBufferPointer(start: report, count: length)
    print(String(format: "[in] +%7.3f id=%02x type=%d %@", now, reportID, type.rawValue, hex(buf)))
    fflush(stdout)
}

for dev in devices {
    let size = (IOHIDDeviceGetProperty(dev, kIOHIDMaxInputReportSizeKey as CFString) as? NSNumber)?.intValue ?? 64
    let box = BufferBox(size: max(size, 64))
    boxes.append(box)
    IOHIDDeviceRegisterInputReportCallback(dev, box.buffer.baseAddress!, box.buffer.count, inputCallback, nil)
    IOHIDDeviceScheduleWithRunLoop(dev, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
    let r = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
    print("[open] \(describe(dev)) -> \(r)")
}

print("[watch] \(duration)s，现在请按键盘上的切换键（Fn+1/Fn+2 之类）……")
fflush(stdout)
// 定时器到点停掉 run loop
let timer = CFRunLoopTimerCreateWithHandler(kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + duration, 0, 0, 0) { _ in
    CFRunLoopStop(CFRunLoopGetCurrent())
}
CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, CFRunLoopMode.defaultMode)
CFRunLoopRun()
print("[done]")
