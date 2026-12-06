<#
.SYNOPSIS
    Dumps all readable parameter and monitoring registers from a Nanjing Oulu EV510 / EV510E VFD over RS485 Modbus RTU.
.DESCRIPTION
    Zero-dependency Windows PowerShell 5.1 script using .NET System.IO.Ports.SerialPort.
    Auto-detects baud/framing (9600/19200/38400, 8N2/8N1/8E1) and handles both:
      - Non-standard 8-byte Oulu/Inovance reply frame (Pd-05 = 30 factory default)
      - Standard 7-byte Modbus RTU reply frame (Pd-05 = 31)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ComPort,

    [string]$OutFile = "vfd_dump.csv",

    [byte]$SlaveId = 1
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-ModbusCrc([byte[]]$data) {
    [int]$crc = 0xFFFF
    foreach ($b in $data) {
        $crc = $crc -bxor $b
        for ($i = 0; $i -lt 8; $i++) {
            if (($crc -band 1) -ne 0) { $crc = ($crc -shr 1) -bxor 0xA001 }
            else { $crc = $crc -shr 1 }
        }
    }
    return [byte[]]@([byte]($crc -band 0xFF), [byte](($crc -shr 8) -band 0xFF))
}

function Read-RegStrict($port, [byte]$slave, [uint16]$addr) {
    [byte[]]$req = @($slave, 0x03, [byte]($addr -shr 8), [byte]($addr -band 0xFF), 0x00, 0x01)
    $req += Get-ModbusCrc $req
    for ($try = 1; $try -le 4; $try++) {
        $port.DiscardInBuffer()
        $port.Write($req, 0, $req.Length)
        $buf = New-Object byte[] 16
        $got = 0
        $deadline = [DateTime]::UtcNow.AddMilliseconds(150)
        while ([DateTime]::UtcNow -lt $deadline) {
            if ($port.BytesToRead -gt 0) {
                $n = $port.Read($buf, $got, ($buf.Length - $got))
                $got += $n
                if ($got -ge 5 -and ($buf[1] -band 0x80) -ne 0) { break }
                if ($got -ge 8) { break }
            } else { Start-Sleep -Milliseconds 2 }
        }
        # Non-standard 8-byte Oulu/Inovance frame (Pd-05 = 30)
        if ($got -eq 8 -and $buf[0] -eq $slave -and $buf[1] -eq 0x03 -and $buf[2] -eq 0x00 -and $buf[3] -eq 0x02) {
            $crc = Get-ModbusCrc $buf[0..5]
            if ($crc[0] -eq $buf[6] -and $crc[1] -eq $buf[7]) {
                $uval = ([int]$buf[4] -shl 8) -bor $buf[5]
                $sval = if ($uval -ge 32768) { $uval - 65536 } else { $uval }
                return @{ Type = 'VAL'; Val = $uval; Signed = $sval; Frame = '8-byte' }
            }
        }
        # Standard 7-byte Modbus RTU frame (Pd-05 = 31)
        if ($got -eq 7 -and $buf[0] -eq $slave -and $buf[1] -eq 0x03 -and $buf[2] -eq 0x02) {
            $crc = Get-ModbusCrc $buf[0..4]
            if ($crc[0] -eq $buf[5] -and $crc[1] -eq $buf[6]) {
                $uval = ([int]$buf[3] -shl 8) -bor $buf[4]
                $sval = if ($uval -ge 32768) { $uval - 65536 } else { $uval }
                return @{ Type = 'VAL'; Val = $uval; Signed = $sval; Frame = '7-byte' }
            }
        }
        # Exception 5-byte frame
        if ($got -ge 5 -and $buf[0] -eq $slave -and ($buf[1] -band 0x80) -ne 0) {
            $crc = Get-ModbusCrc $buf[0..2]
            if ($crc[0] -eq $buf[3] -and $crc[1] -eq $buf[4]) {
                return @{ Type = 'EXC'; Code = $buf[2] }
            }
        }
        Start-Sleep -Milliseconds 15
    }
    return @{ Type = 'TIMEOUT' }
}

$combos = @(
    @(9600,  'None', 'Two'),
    @(9600,  'None', 'One'),
    @(9600,  'Even', 'One'),
    @(19200, 'None', 'Two'),
    @(19200, 'None', 'One'),
    @(19200, 'Even', 'One'),
    @(38400, 'None', 'Two'),
    @(38400, 'None', 'One'),
    @(38400, 'Even', 'One')
)

$port = $null
foreach ($c in $combos) {
    $p = New-Object System.IO.Ports.SerialPort $ComPort, $c[0], $c[1], 8, $c[2]
    try {
        $p.Open()
        $probe = Read-RegStrict $p $SlaveId 0xF002
        if ($probe.Type -eq 'VAL') {
            Write-Host ("Connected on {0}: {1} bps, Parity={2}, Stop={3}, Slave={4}, Frame={5} (P0-02={6})" -f `
                $ComPort, $c[0], $c[1], $c[2], $SlaveId, $probe.Frame, $probe.Val) -ForegroundColor Green
            $port = $p
            break
        }
    } finally {
        if (-not $port -and $p.IsOpen) { $p.Close() }
    }
}

if (-not $port) {
    throw "No Modbus response on $ComPort (SlaveId=$SlaveId). Check A/B wiring, Pd-00..Pd-02, and power."
}

$groups = @(
    @("P0", 0xF0, 32), @("P1", 0xF1, 40), @("P2", 0xF2, 35), @("P3", 0xF3, 30),
    @("P4", 0xF4, 42), @("P5", 0xF5, 25), @("P6", 0xF6, 23), @("P7", 0xF7, 20),
    @("P8", 0xF8, 60), @("P9", 0xF9, 78), @("PA", 0xFA, 32), @("Pb", 0xFB, 12),
    @("PC", 0xFC, 55), @("Pd", 0xFD, 12), @("PE", 0xFE, 99), @("PP", 0x1F, 10),
    @("A0", 0xA0, 12), @("A1", 0xA1, 25), @("A2", 0xA2, 99), @("A5", 0xA5, 15),
    @("A6", 0xA6, 35), @("A7", 0xA7, 15), @("A8", 0xA8, 15), @("A9", 0xA9, 20),
    @("AC", 0xAC, 25), @("d0", 0x70, 82), @("d1", 0x71, 60), @("d3", 0x73, 30)
)

$rows = New-Object System.Collections.Generic.List[string]
$rows.Add("Group,Index,Param,HexAddr,Value,SignedValue")
$timeouts = New-Object System.Collections.Generic.List[string]

try {
    foreach ($g in $groups) {
        $name, $hi, $max = $g
        Write-Host "Reading group $name..."
        $excCount = 0
        for ($i = 0; $i -le $max; $i++) {
            $addr = ($hi -shl 8) -bor $i
            $r = Read-RegStrict $port $SlaveId $addr
            if ($r.Type -eq 'VAL') {
                $excCount = 0
                $paramName = "{0}-{1:D2}" -f $name, $i
                $hexAddr = "0x{0:X4}" -f $addr
                $rows.Add("$name,$i,$paramName,$hexAddr,$($r.Val),$($r.Signed)")
            } elseif ($r.Type -eq 'EXC') {
                $excCount++
                if ($excCount -ge 15) { break }
            } else {
                $timeouts.Add(("{0}-{1:D2}(0x{2:X4})" -f $name, $i, $addr))
            }
        }
    }
} finally {
    if ($port.IsOpen) { $port.Close() }
}

$rows | Set-Content -Path $OutFile -Encoding UTF8
Write-Host ("Saved {0} registers to {1} (timeouts: {2})" -f ($rows.Count - 1), $OutFile, $timeouts.Count) -ForegroundColor Cyan
if ($timeouts.Count -gt 0) {
    Write-Warning ("Timed-out registers: " + ($timeouts -join ", "))
}
