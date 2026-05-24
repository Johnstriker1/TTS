param(
  [int]$Port = 3000
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$PublicDir = Join-Path $Root "public"

$VoiceCatalog = @(
  @{
    id = "aria_global_f"; name = "Aria Global"; gender = "female"; accent = "International English";
    languages = @("en-US", "en-GB", "ur-PK", "hi-IN", "ar-SA", "fr-FR", "es-ES");
    tone = "Warm narrator"; provider = "Browser preview / premium-ready"
  },
  @{
    id = "zayn_south_asia_m"; name = "Zayn Studio"; gender = "male"; accent = "South Asian English";
    languages = @("en-IN", "en-PK", "ur-PK", "hi-IN");
    tone = "Confident commercial"; provider = "Browser preview / premium-ready"
  },
  @{
    id = "sofia_latam_f"; name = "Sofia LatAm"; gender = "female"; accent = "Latin American Spanish";
    languages = @("es-MX", "es-ES", "en-US");
    tone = "Bright conversational"; provider = "Browser preview / premium-ready"
  },
  @{
    id = "noah_british_m"; name = "Noah Editorial"; gender = "male"; accent = "British English";
    languages = @("en-GB", "en-US", "fr-FR", "de-DE");
    tone = "Calm documentary"; provider = "Browser preview / premium-ready"
  }
)

function Write-Http($Stream, [int]$Status, [string]$ContentType, [byte[]]$Body) {
  $Reason = switch ($Status) {
    200 { "OK" }
    400 { "Bad Request" }
    403 { "Forbidden" }
    404 { "Not Found" }
    default { "Server Error" }
  }
  $Header = "HTTP/1.1 $Status $Reason`r`nContent-Type: $ContentType`r`nContent-Length: $($Body.Length)`r`nConnection: close`r`n`r`n"
  $HeaderBytes = [Text.Encoding]::ASCII.GetBytes($Header)
  $Stream.Write($HeaderBytes, 0, $HeaderBytes.Length)
  $Stream.Write($Body, 0, $Body.Length)
}

function Write-Json($Stream, [int]$Status, $Payload) {
  $Json = $Payload | ConvertTo-Json -Depth 12
  Write-Http $Stream $Status "application/json; charset=utf-8" ([Text.Encoding]::UTF8.GetBytes($Json))
}

function Read-Request($Stream) {
  $Buffer = New-Object byte[] 1048576
  $Read = $Stream.Read($Buffer, 0, $Buffer.Length)
  if ($Read -le 0) { return $null }

  $Raw = [Text.Encoding]::UTF8.GetString($Buffer, 0, $Read)
  $Parts = $Raw -split "`r`n`r`n", 2
  $HeaderText = $Parts[0]
  $BodyText = if ($Parts.Count -gt 1) { $Parts[1] } else { "" }
  $HeaderLines = $HeaderText -split "`r`n"
  $RequestLine = $HeaderLines[0] -split " "

  return @{
    method = $RequestLine[0]
    path = (($RequestLine[1] -split "\?")[0])
    body = $BodyText
  }
}

function Read-JsonBody([string]$Body) {
  if ([string]::IsNullOrWhiteSpace($Body)) {
    return @{}
  }
  return $Body | ConvertFrom-Json
}

function Split-Text([string]$Text, [int]$MaxLength) {
  $Clean = ($Text.Trim() -replace "\s+", " ")
  if ($Clean.Length -le $MaxLength) {
    return @($Clean)
  }

  $Chunks = New-Object Collections.Generic.List[string]
  for ($Index = 0; $Index -lt $Clean.Length; $Index += $MaxLength) {
    $Length = [Math]::Min($MaxLength, $Clean.Length - $Index)
    $Chunks.Add($Clean.Substring($Index, $Length))
  }
  return $Chunks.ToArray()
}

function New-Ssml($Text, $Language, $Rate, $Pitch, $Emotion, $PauseMs, $Emphasis) {
  $StyleMap = @{
    neutral = "calm"; happy = "cheerful"; excited = "excited";
    sad = "sad"; serious = "serious"; whisper = "soft"
  }
  $Style = $StyleMap[$Emotion]
  if (-not $Style) { $Style = "calm" }

  $SafeText = [Security.SecurityElement]::Escape($Text)
  $BreakTag = ""
  if ([int]$PauseMs -gt 0) {
    $BreakTag = "<break time=""$([int]$PauseMs)ms""/>"
  }

  $Open = ""
  $Close = ""
  if ($Emphasis) {
    $Open = "<emphasis level=""strong"">"
    $Close = "</emphasis>"
  }

  return @"
<speak version="1.0" xml:lang="$Language">
  <voice name="selected-voice">
    <prosody rate="$([int]$Rate)%" pitch="$([int]$Pitch)%">
      <express-as style="$Style">
        $Open$SafeText$Close$BreakTag
      </express-as>
    </prosody>
  </voice>
</speak>
"@
}

function Serve-Static($Stream, [string]$Path) {
  if ($Path -eq "/") { $Path = "/index.html" }
  $Relative = [Uri]::UnescapeDataString($Path).TrimStart("/") -replace "/", [IO.Path]::DirectorySeparatorChar
  $FilePath = [IO.Path]::GetFullPath((Join-Path $PublicDir $Relative))

  if (-not $FilePath.StartsWith([IO.Path]::GetFullPath($PublicDir))) {
    Write-Http $Stream 403 "text/plain; charset=utf-8" ([Text.Encoding]::UTF8.GetBytes("Forbidden"))
    return
  }

  if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
    Write-Http $Stream 404 "text/plain; charset=utf-8" ([Text.Encoding]::UTF8.GetBytes("Not found"))
    return
  }

  $Extension = [IO.Path]::GetExtension($FilePath).ToLowerInvariant()
  $Mime = switch ($Extension) {
    ".html" { "text/html; charset=utf-8" }
    ".css" { "text/css; charset=utf-8" }
    ".js" { "application/javascript; charset=utf-8" }
    default { "application/octet-stream" }
  }

  Write-Http $Stream 200 $Mime ([IO.File]::ReadAllBytes($FilePath))
}

$Listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Parse("127.0.0.1"), $Port)
$Listener.Start()
Write-Host "Human Voice Studio is running at http://localhost:$Port"

try {
  while ($true) {
    $Client = $Listener.AcceptTcpClient()
    try {
      $Stream = $Client.GetStream()
      $Request = Read-Request $Stream
      if (-not $Request) { continue }

      if ($Request.method -eq "GET" -and $Request.path -eq "/api/voices") {
        Write-Json $Stream 200 @{
          voices = $VoiceCatalog
          limits = @{
            browserPreviewCharacters = 32000
            recommendedChunkCharacters = 4500
            cloneSampleSeconds = "30-180"
            note = "True premium synthesis and cloning require a provider API key and speaker consent."
          }
        }
        continue
      }

      if ($Request.method -eq "POST" -and $Request.path -eq "/api/generate") {
        $Body = Read-JsonBody $Request.body
        if ([string]::IsNullOrWhiteSpace([string]$Body.text)) {
          Write-Json $Stream 400 @{ error = "Text is required." }
          continue
        }

        $MaxChunk = 4500
        if ($Body.maxChunkLength) { $MaxChunk = [int]$Body.maxChunkLength }
        $Chunks = Split-Text ([string]$Body.text) $MaxChunk
        $Ssml = @($Chunks | ForEach-Object {
          New-Ssml $_ ([string]$Body.language) ([int]$Body.rate) ([int]$Body.pitch) ([string]$Body.emotion) ([int]$Body.pauseMs) ([bool]$Body.emphasis)
        })

        Write-Json $Stream 200 @{
          mode = "browser-preview"
          provider = "none"
          requestId = [Guid]::NewGuid().ToString()
          characters = ([string]$Body.text).Length
          chunks = $Chunks.Count
          ssml = $Ssml
          audioUrl = $null
          message = "Generated SSML and chunk plan. Add a provider adapter to return premium audio."
        }
        continue
      }

      if ($Request.method -eq "POST" -and $Request.path -eq "/api/clone") {
        $Body = Read-JsonBody $Request.body
        if (-not [bool]$Body.consent) {
          Write-Json $Stream 400 @{ error = "Voice cloning requires explicit speaker consent." }
          continue
        }

        Write-Json $Stream 200 @{
          cloneId = "clone_$(-join ((1..12) | ForEach-Object { "{0:x}" -f (Get-Random -Minimum 0 -Maximum 16) }))"
          status = "profile-ready-for-provider"
          name = $(if ($Body.name) { [string]$Body.name } else { "Untitled Clone" })
          message = "Clone profile created. Connect a cloning provider to train or register the uploaded samples."
        }
        continue
      }

      Serve-Static $Stream $Request.path
    }
    catch {
      if ($Stream) {
        Write-Json $Stream 500 @{ error = $_.Exception.Message }
      }
    }
    finally {
      $Client.Close()
    }
  }
}
finally {
  $Listener.Stop()
}
