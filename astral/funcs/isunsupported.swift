//
//  isunsupported.swift
//  lara
//
//  Created by ruter on 30.03.26.
//

import UIKit
import Darwin

func devicemachine() -> String {
    var sysinfo = utsname()
    uname(&sysinfo)

    let mirror = Mirror(reflecting: sysinfo.machine)
    return mirror.children.reduce("") { identifier, element in
        guard let value = element.value as? Int8, value != 0 else { return identifier }
        return identifier + String(UnicodeScalar(UInt8(value)))
    }
}

func hasmie() -> Bool {
    let machine = devicemachine()
    
    if machine.contains("iPhone18,") {
        return true
    }
    
    return false
}

func isunsupported() -> Bool {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    
    if v.majorVersion < 16 {
        return true
    }
    
    if v.majorVersion > 27 {
        return true
    }
    
    if v.majorVersion == 27 {
        // iOS 27.0 - 27.2.1 is supported through the Terminus ANE backend.
        if v.minorVersion > 2 { return true }
        if v.minorVersion == 2 && v.patchVersion > 1 { return true }
    }
    
    if v.majorVersion == 26 {
        if v.minorVersion > 0 { return true }
        if v.minorVersion == 0 && v.patchVersion > 1 { return true }
    }
    
    // DarkSword cannot run on A19+ devices because of MIE. Terminus targets
    // iOS 27 and works on A13 through A20 Pro, including those devices.
    if hasmie() && v.majorVersion < 27 {
        return true
    }
    
    if isdebugged() {
        return true
    }
    
    return false
}
