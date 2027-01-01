import Foundation

/// A release on GitHub, as far as updating needs it.
public struct Release: Equatable, Sendable {
    public var version: String
    /// The app, zipped. Nil while a release is still being put together.
    public var zip: URL?

    public init(version: String, zip: URL?) { self.version = version; self.zip = zip }

    /// From GitHub's answer to `/releases/latest`.
    public init(json: Data) throws {
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Body: Decodable { let tag_name: String; let assets: [Asset] }
        let body = try JSONDecoder().decode(Body.self, from: json)
        version = body.tag_name.hasPrefix("v") ? String(body.tag_name.dropFirst()) : body.tag_name
        let name = "NiteCap-\(version)-mac.zip"
        zip = body.assets.first { $0.name == name }?.browser_download_url
    }

    /// 0.10.0 is newer than 0.9.3. Anything that isn't plain numbers is never newer.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int]? {
            let p = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            return p.contains(nil) ? nil : p.compactMap { $0 }
        }
        guard let x = parts(a), let y = parts(b) else { return false }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

public enum UpdateScripts {
    /// Puts the new app in the old one's place, and the old one back if that fails.
    public static let swap = #"""
    #!/bin/sh
    new="$1"; target="$2"; folder="$3"
    [ -d "$new" ] || exit 1
    old="$folder/previous.app"
    rm -rf "$old"
    mv "$target" "$old" || exit 1
    if mv "$new" "$target"; then
      rm -rf "$old"
      exit 0
    fi
    rm -rf "$target"
    mv "$old" "$target"
    exit 1
    """#

    /// Waits for NiteCap to quit, swaps, opens whichever NiteCap is there, and tidies up.
    /// A password is asked for only when this person can't change the app themselves.
    public static let update = #"""
    #!/bin/sh
    pid="$1"; new="$2"; target="$3"; folder="$4"; swap="$5"
    echo "$(date '+%Y-%m-%d %H:%M:%S') updating"
    i=0
    while kill -0 "$pid" 2>/dev/null; do
      i=$((i + 1))
      if [ "$i" -gt 300 ]; then echo "NiteCap didn't quit; nothing was changed"; rm -rf "$folder"; exit 1; fi
      sleep 0.1
    done
    if [ -w "$(dirname "$target")" ] && [ -w "$target" ]; then
      /bin/sh "$swap" "$new" "$target" "$folder"
    else
      /usr/bin/osascript \
        -e 'on run argv' \
        -e 'do shell script "/bin/sh " & quoted form of item 1 of argv & " " & quoted form of item 2 of argv & " " & quoted form of item 3 of argv & " " & quoted form of item 4 of argv with prompt "NiteCap needs your password to install its update." with administrator privileges' \
        -e 'end run' "$swap" "$new" "$target" "$folder"
    fi
    if [ $? -eq 0 ]; then echo "installed"; else echo "couldn't install; the old version is still in place"; fi
    /usr/bin/open "$target"
    rm -rf "$folder"
    """#
}
