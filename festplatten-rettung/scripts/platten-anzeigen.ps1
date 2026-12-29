# Zeigt alle Platten, ihre Partitionen und gemeldete Lesefehler. Aendert nichts, braucht keine Administratorrechte.
param([int]$Tage = 30)
Get-Disk | Sort-Object Number | Select-Object Number, FriendlyName, @{n='GB';e={[math]::Round($_.Size / 1GB)}}, BusType, PartitionStyle, IsBoot, IsOffline, IsReadOnly, HealthStatus | Format-Table -AutoSize | Out-String -Width 200
Get-Partition -ErrorAction SilentlyContinue | Sort-Object DiskNumber, Offset | Select-Object DiskNumber, PartitionNumber, DriveLetter, @{n='AbGB';e={[math]::Round($_.Offset / 1GB, 1)}}, @{n='GB';e={[math]::Round($_.Size / 1GB, 1)}}, Type | Format-Table -AutoSize | Out-String -Width 200
"Meldungen zu Datentraegern in den letzten $Tage Tagen:"
$e = Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = (Get-Date).AddDays(-$Tage) } -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -match '^disk$|UASPStor|storahci|stornvme|Ntfs' -and $_.Level -in 1, 2, 3 }
if ($e) { $e | Group-Object ProviderName, Id | Sort-Object Count -Descending | ForEach-Object { "{0,6}x {1} | zuletzt {2} | {3}" -f $_.Count, $_.Name, $_.Group[0].TimeCreated, (($_.Group[0].Message -split "`n")[0]) } } else { '  keine' }
