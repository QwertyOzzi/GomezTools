# GomezTools (c) 2026 Zagomez, t.me/attackpharse. License: GomezTools/LICENSE.txt
# cOBS TEST 6. Local-only read-only thumbnail worker. Do not execute in GTA process.
param([Parameter(Mandatory=$true)][string]$Manifest)
$ErrorActionPreference = 'Stop'
$report = Join-Path (Split-Path $Manifest -Parent) 'cobs_batch.status'
$reportTemp = $report + '.writing'
$logs = New-Object 'System.Collections.Generic.List[string]'
$success = 0
$failed = 0
$firstError = ''
$engine = if ([IntPtr]::Size -eq 8) { 'x64' } else { 'x86' }
$logs.Add('cOBS TEST 6 - Windows Shell thumbnails')
$logs.Add(('Engine: PowerShell ' + $engine))
try {
    # Raw IntPtr avoids ambiguity when marshalling the C++ void** output.
    # Normalize E:/OBS\video.mp4 to E:\OBS\video.mp4 before passing it to Shell.
    Add-Type -Language CSharp -ReferencedAssemblies @('System.Drawing.dll') -TypeDefinition @'
using System;
using System.IO;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class CobsWindowsThumb6 {
    [StructLayout(LayoutKind.Sequential)]
    public struct SIZE { public int cx, cy; }

    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"),
      InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItemImageFactory {
        [PreserveSig] int GetImage(SIZE size, uint flags, out IntPtr hBitmap);
    }

    [DllImport("shell32.dll", CharSet=CharSet.Unicode, ExactSpelling=true)]
    private static extern int SHCreateItemFromParsingName(
      [MarshalAs(UnmanagedType.LPWStr)] string path, IntPtr bindContext,
      [In] ref Guid iid, out IntPtr ppv);

    [DllImport("gdi32.dll", ExactSpelling=true)]
    private static extern bool DeleteObject(IntPtr value);

    public static string Normalize(string path) {
        if (String.IsNullOrEmpty(path)) throw new ArgumentException("Empty source path");
        return Path.GetFullPath(path.Trim('"').Replace('/', '\\'));
    }

    public static string Extract(string source, string destination) {
        IntPtr itemPtr = IntPtr.Zero;
        IntPtr factoryPtr = IntPtr.Zero;
        IntPtr bitmapPtr = IntPtr.Zero;
        IShellItemImageFactory factory = null;
        try {
            string path = Normalize(source);
            if (!File.Exists(path)) return "SourceMissing (normalized path)";
            Guid itemGuid = new Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe");
            Guid factoryGuid = new Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b");
            int hr = SHCreateItemFromParsingName(path, IntPtr.Zero, ref itemGuid, out itemPtr);
            if (hr != 0 || itemPtr == IntPtr.Zero) {
                // Some Shell implementations support the image factory IID directly.
                int directHr = SHCreateItemFromParsingName(path, IntPtr.Zero, ref factoryGuid, out factoryPtr);
                if (directHr != 0 || factoryPtr == IntPtr.Zero)
                    return "SHCreateItem(IShellItem) 0x" + ((uint)hr).ToString("X8") +
                           "; directFactory 0x" + ((uint)directHr).ToString("X8");
            } else {
                hr = Marshal.QueryInterface(itemPtr, ref factoryGuid, out factoryPtr);
                if (hr != 0 || factoryPtr == IntPtr.Zero) return "QueryInterface 0x" + ((uint)hr).ToString("X8");
            }
            object obj = Marshal.GetTypedObjectForIUnknown(factoryPtr, typeof(IShellItemImageFactory));
            factory = (IShellItemImageFactory)obj;
            // 8 = SIIGBF_THUMBNAILONLY. Avoid showing just a generic file icon.
            hr = factory.GetImage(new SIZE { cx = 256, cy = 144 }, 8u, out bitmapPtr);
            if (hr != 0 || bitmapPtr == IntPtr.Zero) return "GetImage 0x" + ((uint)hr).ToString("X8");
            using (Bitmap img = Image.FromHbitmap(bitmapPtr)) {
                string stage = destination + ".part";
                try {
                    img.Save(stage, ImageFormat.Png);
                    if (!File.Exists(destination)) File.Move(stage, destination);
                } finally { if (File.Exists(stage)) File.Delete(stage); }
            }
            return "OK (Shell)";
        } catch (Exception ex) { return ex.GetType().Name + ": " + ex.Message; }
        finally {
            if (bitmapPtr != IntPtr.Zero) DeleteObject(bitmapPtr);
            if (factory != null) { try { Marshal.ReleaseComObject(factory); } catch {} }
            if (factoryPtr != IntPtr.Zero) Marshal.Release(factoryPtr);
            if (itemPtr != IntPtr.Zero) Marshal.Release(itemPtr);
        }
    }
}
'@
    $ffmpeg = Get-Command 'ffmpeg.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ffmpeg) { $logs.Add('Optional FFmpeg fallback: available') }
    else { $logs.Add('Optional FFmpeg fallback: not installed') }
    $lines = [System.IO.File]::ReadAllLines($Manifest, [System.Text.Encoding]::UTF8)
    foreach ($line in $lines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $fields = $line.Split([char]9)
        if ($fields.Length -ne 2) { $failed++; $logs.Add('FAIL: Invalid manifest line'); continue }
        try {
            $srcRaw = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($fields[0]))
            $dstRaw = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($fields[1]))
            $src = [CobsWindowsThumb6]::Normalize($srcRaw)
            $dst = [CobsWindowsThumb6]::Normalize($dstRaw)
            if (-not [System.IO.File]::Exists($src)) {
                $failed++
                $logs.Add('FAIL: Missing source: ' + $src)
                if ($firstError -eq '') { $firstError = 'Source missing (after normalizing path)' }
                continue
            }
            if ([System.IO.File]::Exists($dst)) { $success++; $logs.Add('OK: cached'); continue }
            $reason = [CobsWindowsThumb6]::Extract($src, $dst)
            if (-not $reason.StartsWith('OK') -and $ffmpeg) {
                $stage = $dst + '.tmp.png'
                try {
                    $info = New-Object System.Diagnostics.ProcessStartInfo
                    $info.FileName = $ffmpeg.Source
                    $info.Arguments = '-hide_banner -nostdin -loglevel error -ss 00:00:01 -i "' + $src.Replace('"','') + '" -frames:v 1 -vf scale=256:144:force_original_aspect_ratio=decrease -y "' + $stage.Replace('"','') + '"'
                    $info.UseShellExecute = $false
                    $info.CreateNoWindow = $true
                    $proc = [System.Diagnostics.Process]::Start($info)
                    if ($proc.WaitForExit(7000) -and $proc.ExitCode -eq 0 -and [System.IO.File]::Exists($stage)) {
                        [System.IO.File]::Move($stage, $dst)
                        $reason = 'OK (FFmpeg)'
                    } else { if (-not $proc.HasExited) { $proc.Kill() } }
                    $proc.Dispose()
                } catch { $reason = $reason + '; ffmpeg: ' + $_.Exception.Message }
                finally { if ([System.IO.File]::Exists($stage)) { Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue } }
            }
            if ([System.IO.File]::Exists($dst)) {
                $success++
                $logs.Add('OK: ' + [System.IO.Path]::GetFileName($src) + ' | ' + $reason)
            } else {
                $failed++
                if ($firstError -eq '') { $firstError = $reason }
                $logs.Add('FAIL: ' + [System.IO.Path]::GetFileName($src) + ' | ' + $reason + ' | path=' + $src)
            }
        } catch {
            $failed++
            if ($firstError -eq '') { $firstError = $_.Exception.Message }
            $logs.Add('FAIL: ' + $_.Exception.ToString())
        }
    }
} catch {
    $failed++
    if ($firstError -eq '') { $firstError = 'PowerShell: ' + $_.Exception.Message }
    $logs.Add('FATAL: ' + $_.Exception.ToString())
}
$header = 'Ready: ' + $success + ', failed: ' + $failed + ', engine: ' + $engine
$summary = if ($firstError -ne '') { 'Reason: ' + $firstError } else { 'OK: thumbnails completed' }
try {
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $linesOut = [string[]](@($header, $summary) + $logs.ToArray())
    [System.IO.File]::WriteAllLines($reportTemp, $linesOut, $encoding)
    if ([System.IO.File]::Exists($report)) { [System.IO.File]::Delete($report) }
    [System.IO.File]::Move($reportTemp, $report)
} catch {
    try { [System.IO.File]::WriteAllText(($Manifest + '.error'), ('Report error: ' + $_.Exception.Message)) } catch {}
}
