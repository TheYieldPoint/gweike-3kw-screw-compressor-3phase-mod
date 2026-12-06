<#
.SYNOPSIS
    Configures a factory-fresh Oulu EV510E-0037G-T4 VFD for the Gweike / Huitong Xinda 3.7 kW PM screw compressor.
.DESCRIPTION
    Dry-run by default. Pass -Apply to actually write to VFD EEPROM over RS485 Modbus.
    Pass -ReverseRotation to also set P0-09 = 1 (equivalent to swapping two output leads).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ComPort,

    [byte]$SlaveId = 1,

    [switch]$Apply,

    [switch]$ReverseRotation
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$writes = @(
    @{ Name = "P0-10"; Addr = 0xF00A; Val = 20000; Note = "Max frequency 200.00 Hz (unlock limits first)" },
    @{ Name = "P0-12"; Addr = 0xF00C; Val = 20000; Note = "Upper frequency limit 200.00 Hz" },
    @{ Name = "P0-14"; Addr = 0xF00E; Val = 10000; Note = "Lower frequency limit 100.00 Hz" },
    @{ Name = "P0-02"; Addr = 0xF002; Val = 2;     Note = "Command source = RS485" },
    @{ Name = "P0-03"; Addr = 0xF003; Val = 9;     Note = "Frequency source = RS485" },
    @{ Name = "P1-04"; Addr = 0xF104; Val = 20000; Note = "Motor rated frequency 200.00 Hz (8-pole PMSM)" },
    @{ Name = "P1-05"; Addr = 0xF105; Val = 3000;  Note = "Motor rated speed 3000 RPM" },
    @{ Name = "P1-16"; Addr = 0xF110; Val = 2272;  Note = "Stator resistance 2.272 ohm" },
    @{ Name = "P1-17"; Addr = 0xF111; Val = 1223;  Note = "Ld inductance 12.23 mH" },
    @{ Name = "P1-18"; Addr = 0xF112; Val = 2605;  Note = "Lq inductance 26.05 mH" },
    @{ Name = "P1-20"; Addr = 0xF114; Val = 3650;  Note = "Back-EMF 365.0 V" },
    @{ Name = "P2-13"; Addr = 0xF20D; Val = 6862;  Note = "Vector loop tuning" },
    @{ Name = "P2-14"; Addr = 0xF20E; Val = 2035;  Note = "Vector loop tuning" },
    @{ Name = "P2-15"; Addr = 0xF20F; Val = 6862;  Note = "Vector loop tuning" },
    @{ Name = "P2-16"; Addr = 0xF210; Val = 2035;  Note = "Vector loop tuning" },
    @{ Name = "P2-25"; Addr = 0xF219; Val = 1;     Note = "Flux-weakening / vector parameter" },
    @{ Name = "P2-33"; Addr = 0xF221; Val = 150;   Note = "Current loop / SVC filter" },
    @{ Name = "P5-03"; Addr = 0xF503; Val = 1;     Note = "Output terminal setting" },
    @{ Name = "P5-04"; Addr = 0xF504; Val = 0;     Note = "Output terminal setting" },
    @{ Name = "P9-75"; Addr = 0xF94B; Val = 0;     Note = "Disable initial-position fault on restart" },
    @{ Name = "Pd-06"; Addr = 0xFD06; Val = 1;     Note = "Modbus current resolution = 0.1 A" },
    @{ Name = "Pd-05"; Addr = 0xFD05; Val = 31;    Note = "Standard 7-byte Modbus RTU frame" },
    @{ Name = "Pd-01"; Addr = 0xFD01; Val = 3;     Note = "Serial format = 8N1 (write last)" }
)

if ($ReverseRotation) {
    $writes = @(@{ Name = "P0-09"; Addr = 0xF009; Val = 1; Note = "Reverse running direction in firmware" }) + $writes
}

if (-not $Apply) {
    Write-Host "DRY RUN (no writes performed). Pass -Apply to write these $($writes.Count) registers to $ComPort (Slave $SlaveId):" -ForegroundColor Yellow
    $writes | ForEach-Object {
        [PSCustomObject]@{
            Param = $_.Name
            Hex   = ("0x{0:X4}" -f $_.Addr)
            Value = $_.Val
            Note  = $_.Note
        }
    } | Format-Table -AutoSize
    exit 0
}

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

function Read-RegAny($port, [byte]$slave, [uint16]$addr, [switch]$Std7Only) {
    [byte[]]$req = @($slave, 0x03, [byte]($addr -shr 8), [byte]($addr -band 0xFF), 0x00, 0x01)
    $req += Get-ModbusCrc $req
    for ($try = 1; $try -le 3; $try++) {
        $port.DiscardInBuffer()
        $port.Write($req, 0, $req.Length)
        $buf = New-Object byte[] 16
        $got = 0
        $deadline = [DateTime]::UtcNow.AddMilliseconds(160)
        while ([DateTime]::UtcNow -lt $deadline) {
            if ($port.BytesToRead -gt 0) {
                $n = $port.Read($buf, $got, ($buf.Length - $got))
                $got += $n
                if ($got -ge 5 -and ($buf[1] -band 0x80) -ne 0) { break }
                if ($Std7Only -and $got -ge 7) { break }
                if (-not $Std7Only -and $got -ge 8) { break }
            } else { Start-Sleep -Milliseconds 2 }
        }
        if (-not $Std7Only -and $got -eq 8 -and $buf[0] -eq $slave -and $buf[1] -eq 0x03 -and $buf[2] -eq 0x00 -and $buf[3] -eq 0x02) {
            $crc = Get-ModbusCrc $buf[0..5]
            if ($crc[0] -eq $buf[6] -and $crc[1] -eq $buf[7]) {
                return ([int]$buf[4] -shl 8) -bor $buf[5]
            }
        }
        if ($got -eq 7 -and $buf[0] -eq $slave -and $buf[1] -eq 0x03 -and $buf[2] -eq 0x02) {
            $crc = Get-ModbusCrc $buf[0..4]
            if ($crc[0] -eq $buf[5] -and $crc[1] -eq $buf[6]) {
                return ([int]$buf[3] -shl 8) -bor $buf[4]
            }
        }
        Start-Sleep -Milliseconds 15
    }
    return $null
}

function Write-Reg($port, [byte]$slave, [uint16]$addr, [uint16]$val) {
    [byte[]]$req = @(
        $slave, 0x06,
        [byte]($addr -shr 8), [byte]($addr -band 0xFF),
        [byte]($val -shr 8), [byte]($val -band 0xFF)
    )
    $req += Get-ModbusCrc $req
    for ($try = 1; $try -le 3; $try++) {
        $port.DiscardInBuffer()
        $port.Write($req, 0, $req.Length)
        $buf = New-Object byte[] 16
        $got = 0
        $deadline = [DateTime]::UtcNow.AddMilliseconds(250)
        while ([DateTime]::UtcNow -lt $deadline) {
            if ($port.BytesToRead -gt 0) {
                $n = $port.Read($buf, $got, ($buf.Length - $got))
                $got += $n
                if ($got -ge 5 -and ($buf[1] -band 0x80) -ne 0) { break }
                if ($got -ge 8) { break }
            } else { Start-Sleep -Milliseconds 3 }
        }
        if ($got -eq 8 -and $buf[0] -eq $slave -and $buf[1] -eq 0x06) {
            $crc = Get-ModbusCrc $buf[0..5]
            if ($crc[0] -eq $buf[6] -and $crc[1] -eq $buf[7]) {
                $echoAddr = ([uint16]$buf[2] -shl 8) -bor $buf[3]
                $echoVal  = ([uint16]$buf[4] -shl 8) -bor $buf[5]
                if ($echoAddr -eq $addr -and $echoVal -eq $val) {
                    Start-Sleep -Milliseconds 50
                    return "OK"
                }
            }
        }
        if ($got -ge 5 -and $buf[0] -eq $slave -and ($buf[1] -band 0x80) -ne 0) {
            $crc = Get-ModbusCrc $buf[0..2]
            if ($crc[0] -eq $buf[3] -and $crc[1] -eq $buf[4]) {
                return "EXC_$($buf[2])"
            }
        }
        Start-Sleep -Milliseconds 30
    }
    return "TIMEOUT"
}

$combos = @(
    @(9600,  'None', 'Two'),
    @(9600,  'None', 'One'),
    @(9600,  'Even', 'One'),
    @(19200, 'None', 'Two'),
    @(19200, 'None', 'One'),
    @(38400, 'None', 'Two'),
    @(38400, 'None', 'One')
)

$port = $null
foreach ($c in $combos) {
    $p = New-Object System.IO.Ports.SerialPort $ComPort, $c[0], $c[1], 8, $c[2]
    try {
        $p.Open()
        $v = Read-RegAny $p $SlaveId 0xF002
        if ($null -ne $v) {
            Write-Host ("Connected on {0}: {1} bps {2}/8/{3} (Slave={4})" -f $ComPort, $c[0], $c[1], $c[2], $SlaveId) -ForegroundColor Green
            $port = $p
            break
        }
    } finally {
        if (-not $port -and $p.IsOpen) { $p.Close() }
    }
}

if (-not $port) {
    throw "No Modbus response on $ComPort (SlaveId=$SlaveId)."
}

try {
    foreach ($w in $writes) {
        $res = Write-Reg $port $SlaveId ([uint16]$w.Addr) ([uint16]$w.Val)
        Write-Host ("WRITE {0} (0x{1:X4}) = {2} => {3}" -f $w.Name, $w.Addr, $w.Val, $res)
        if ($res -ne "OK" -and $w.Name -ne "Pd-01") {
            throw "Write failed on $($w.Name): $res"
        }
    }
} finally {
    if ($port.IsOpen) { $port.Close() }
}

Write-Host "Reopening $ComPort at 9600 8N1 (standard 7-byte Modbus RTU) for readback verification..." -ForegroundColor Cyan
$verifyPort = New-Object System.IO.Ports.SerialPort $ComPort, 9600, 'None', 8, 'One'
$verifyPort.Open()
$failures = 0
try {
    foreach ($w in $writes) {
        $actual = Read-RegAny $verifyPort $SlaveId ([uint16]$w.Addr) -Std7Only
        if ($actual -eq $w.Val) {
            Write-Host ("VERIFY {0} = {1} [OK]" -f $w.Name, $actual) -ForegroundColor Green
        } else {
            Write-Host ("VERIFY {0}: expected {1}, got {2} [FAIL]" -f $w.Name, $w.Val, $actual) -ForegroundColor Red
            $failures++
        }
    }
} finally {
    $verifyPort.Close()
}

if ($failures -gt 0) {
    throw "Verification failed on $failures register(s)."
}
Write-Host "All $($writes.Count) registers written and verified over 9600 8N1 standard Modbus RTU." -ForegroundColor Green
