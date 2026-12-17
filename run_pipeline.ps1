<#
.SYNOPSIS
    Builds RetailDW end to end: generate data -> create objects -> Bronze -> Silver -> Gold -> tests.

.PARAMETER Server
    SQL Server instance (Windows authentication). Default: local default instance.

.PARAMETER StagingPath
    Folder the CSV files are copied to before BULK INSERT. It must be readable by
    the SQL Server service account, which usually cannot read user folders such
    as OneDrive or Desktop.

.PARAMETER SkipDataGeneration
    Reuse the CSV files already in data\raw.

.EXAMPLE
    .\run_pipeline.ps1
    .\run_pipeline.ps1 -Server "localhost\SQLEXPRESS" -StagingPath "D:\staging\retail"
#>
param(
    [string]$Server = ".",
    [string]$StagingPath = "C:\RetailDW\raw",
    [switch]$SkipDataGeneration
)

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot

function New-SqlConnection([string]$Database) {
    $cn = New-Object System.Data.SqlClient.SqlConnection "Server=$Server;Database=$Database;Integrated Security=true;Application Name=RetailDW pipeline"
    # Show PRINT output, but skip the noisy "Changed database context" messages.
    $cn.add_InfoMessage({ param($s, $e) if ($e.Message -notlike "Changed database context*") { Write-Host $e.Message } })
    $cn.Open()
    return $cn
}

# Runs a script that contains GO separators. All batches share one connection,
# so USE statements carry over from one batch to the next, as in SSMS.
function Invoke-SqlBatchFile {
    param([string]$Path, [string]$Database = "master")
    Write-Host "-> $(Resolve-Path -Relative $Path)" -ForegroundColor Cyan
    $text = Get-Content -Raw -Encoding UTF8 $Path
    $batches = [regex]::Split($text, '(?im)^\s*GO\s*$') | Where-Object { $_.Trim() }
    $cn = New-SqlConnection $Database
    try {
        foreach ($batch in $batches) {
            $cmd = $cn.CreateCommand()
            $cmd.CommandText = $batch
            $cmd.CommandTimeout = 600
            $cmd.ExecuteNonQuery() | Out-Null
        }
    }
    finally { $cn.Close() }
}

function Invoke-Sql {
    param([string]$Query, [string]$Database = "RetailDW", [switch]$AsTable)
    $cn = New-SqlConnection $Database
    try {
        $cmd = $cn.CreateCommand()
        $cmd.CommandText = $Query
        $cmd.CommandTimeout = 600
        if ($AsTable) {
            $table = New-Object System.Data.DataTable
            $table.Load($cmd.ExecuteReader())
            return ,$table
        }
        $cmd.ExecuteNonQuery()
    }
    finally { $cn.Close() }
}

$sw = [Diagnostics.Stopwatch]::StartNew()

# 1. Source data
if (-not $SkipDataGeneration) {
    Write-Host "`n[1/5] Generating source data" -ForegroundColor Yellow
    python "$root\data\generate_data.py"
    if ($LASTEXITCODE -ne 0) { throw "Data generation failed" }
}

New-Item -ItemType Directory -Force $StagingPath | Out-Null
Copy-Item "$root\data\raw\*.csv" $StagingPath -Force

# 2. Database objects
Write-Host "`n[2/5] Creating database objects" -ForegroundColor Yellow
Push-Location $root
try {
    Invoke-SqlBatchFile "scripts\00_init_database.sql"
    foreach ($layer in "bronze", "silver", "gold") {
        Get-ChildItem "scripts\$layer\*.sql" | Sort-Object Name | ForEach-Object {
            Invoke-SqlBatchFile $_.FullName -Database "RetailDW"
        }
    }
}
finally { Pop-Location }

# 3-4. Load layers
Write-Host "`n[3/5] Loading Bronze" -ForegroundColor Yellow
Invoke-Sql "EXEC bronze.load_bronze @data_path = N'$($StagingPath.Replace("'", "''"))';" | Out-Null

Write-Host "`n[4/5] Loading Silver and Gold" -ForegroundColor Yellow
Invoke-Sql "EXEC silver.load_silver;" | Out-Null
Invoke-Sql "EXEC gold.load_gold;" | Out-Null

# 5. Tests
Write-Host "`n[5/5] Data quality checks" -ForegroundColor Yellow
$checkSql = [regex]::Split((Get-Content -Raw -Encoding UTF8 "$root\tests\data_quality_checks.sql"), '(?im)^\s*GO\s*$')[-1]
$checks = Invoke-Sql -AsTable -Query $checkSql
$checks | Format-Table -AutoSize | Out-String | Write-Host

$failed = @($checks | Where-Object { $_.result -eq "FAIL" }).Count
Write-Host ("Finished in {0:N1}s - {1} failed check(s)" -f $sw.Elapsed.TotalSeconds, $failed) `
    -ForegroundColor $(if ($failed) { "Red" } else { "Green" })
if ($failed) { exit 1 }
