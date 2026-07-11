import os

/// AIDEV-NOTE: house rule — every log statement must carry a unique grepable [CODE] suffix.
public enum Log {
    public static let general = Logger(subsystem: "com.openstat.app", category: "general")
    public static let modules = Logger(subsystem: "com.openstat.app", category: "modules")
}
