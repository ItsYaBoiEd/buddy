# Sign in with OpenRouter (OAuth PKCE) for local buddy.
function New-BuddyUrlSafeToken([int]$Bytes = 32) {
    $buffer = New-Object byte[] $Bytes
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($buffer) } finally { $rng.Dispose() }
    return [Convert]::ToBase64String($buffer).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function Get-BuddyBase64UrlChallenge([string]$Verifier) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($Verifier))
        return [Convert]::ToBase64String($hash).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    } finally { $sha.Dispose() }
}

function Get-BuddyOpenRouterCallbackCode([Net.Sockets.TcpListener]$Listener, [int]$Port, [string]$ExpectedState, [int]$TimeoutSeconds = 300) {
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    $pendingClient = $null
    $spareClient = $null
    $autoCode = [string]$env:BUDDY_TEST_OPENROUTER_CODE
    if ($autoCode) {
        try {
            if ($env:BUDDY_TEST_OPENROUTER_SPARE -eq '1') {
                # Simulate a browser opening a spare connection that sends nothing.
                $spareClient = [Net.Sockets.TcpClient]::new()
                $spareClient.Connect('127.0.0.1', $Port)
            }
            $pendingClient = [Net.WebClient]::new()
            $callbackUrl = "http://127.0.0.1:$Port/callback?code=$([Uri]::EscapeDataString($autoCode))&state=$([Uri]::EscapeDataString($ExpectedState))"
            $null = $pendingClient.DownloadStringTaskAsync($callbackUrl)
        } catch {
            Write-BuddyCatch -Context 'starting the simulated OpenRouter browser callback' -ErrorRecord $_
            $pendingClient = $null
        }
    }
    try {
        while ([DateTime]::UtcNow -lt $deadline) {
            if (-not $Listener.Pending()) { Start-Sleep -Milliseconds 100; continue }
            $client = $Listener.AcceptTcpClient()
            try {
                $requestLine = $null
                try {
                    $stream = $client.GetStream()
                    $stream.ReadTimeout = 3000
                    $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII, $false, 2048, $true)
                    $requestLine = $reader.ReadLine()
                    while ($true) {
                        $line = $reader.ReadLine()
                        if ($null -eq $line -or $line -eq '') { break }
                    }
                } catch {
                    Write-BuddyCatch -Context 'reading an OpenRouter callback connection (spare or closed browser connection)' -ErrorRecord $_ -Level 'DEBUG'
                    continue
                }
                if (-not $requestLine) { continue }
                $path = ''
                if ($requestLine -match '^\S+\s+(\S+)') { $path = $Matches[1] }
                $uri = $null
                $code = ''
                $state = ''
                $authError = ''
                if ([Uri]::TryCreate("http://127.0.0.1:$Port$path", [UriKind]::Absolute, [ref]$uri)) {
                    foreach ($pair in $uri.Query.TrimStart('?').Split('&')) {
                        if (-not $pair) { continue }
                        $name, $value = $pair.Split('=', 2)
                        $decoded = [Uri]::UnescapeDataString(($value -replace '\+', ' '))
                        switch ($name) {
                            'code' { $code = $decoded }
                            'state' { $state = $decoded }
                            'error' { $authError = $decoded }
                            'error_description' { $authError = $decoded }
                        }
                    }
                }
                $callbackPath = $path -match '^/callback(?:\?|$)'
                $ok = ($code -and $state -ceq $ExpectedState -and $callbackPath)
                $body = if ($ok) {
                    '<!doctype html><meta charset="utf-8"><title>buddy</title><body style="font-family:system-ui,sans-serif;text-align:center;padding:48px"><h2>You are signed in to buddy</h2><p>You can close this tab and return to buddy.</p></body>'
                } else {
                    '<!doctype html><meta charset="utf-8"><title>buddy</title><body style="font-family:system-ui,sans-serif;text-align:center;padding:48px"><h2>Sign-in did not finish</h2><p>Return to buddy and try again.</p></body>'
                }
                $bytes = [Text.Encoding]::UTF8.GetBytes($body)
                $head = "HTTP/1.1 200 OK`r`nContent-Type: text/html; charset=utf-8`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n"
                $headBytes = [Text.Encoding]::ASCII.GetBytes($head)
                $stream.Write($headBytes, 0, $headBytes.Length)
                $stream.Write($bytes, 0, $bytes.Length)
                $stream.Flush()
                if ($ok) { return $code }
                if ($authError -and $state -ceq $ExpectedState -and $callbackPath) { throw "OpenRouter sign-in was not approved: $authError" }
            } finally {
                $client.Dispose()
            }
        }
        throw 'Timed out waiting for OpenRouter sign-in. Try again.'
    } finally {
        if ($pendingClient) { $pendingClient.Dispose() }
        if ($spareClient) { $spareClient.Dispose() }
    }
}

function Get-OpenRouterSignInKey {
    $authOrigin = 'https://openrouter.ai'
    $exchangeOrigin = 'https://openrouter.ai'
    if ($env:BUDDY_TEST_OPENROUTER_AUTH_ORIGIN -match '^http://127\.0\.0\.1:\d+$') { $authOrigin = $env:BUDDY_TEST_OPENROUTER_AUTH_ORIGIN.TrimEnd('/') }
    if ($env:BUDDY_TEST_OPENROUTER_EXCHANGE_ORIGIN -match '^http://127\.0\.0\.1:\d+$') { $exchangeOrigin = $env:BUDDY_TEST_OPENROUTER_EXCHANGE_ORIGIN.TrimEnd('/') }
    $verifier = New-BuddyUrlSafeToken 32
    $challenge = Get-BuddyBase64UrlChallenge $verifier
    $state = New-BuddyUrlSafeToken 16
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    try {
        $port = ([Net.IPEndPoint]$listener.LocalEndpoint).Port
        $callback = "http://127.0.0.1:$port/callback"
        $url = "$authOrigin/auth?callback_url=$([Uri]::EscapeDataString($callback))&code_challenge=$challenge&code_challenge_method=S256&state=$state&key_label=buddy"
        Write-Host ''
        Write-Host 'Sign in with OpenRouter: approve the request in your browser. buddy gets its own key tied to your account and never sees your password.'
        Write-Host "If your browser did not open, copy this link: $url"
        if (-not $env:BUDDY_TEST_OPENROUTER_CODE -and $env:BUDDY_TEST_NO_WAIT -ne '1') {
            $opened = Open-BuddyBrowser $url
            if ($opened) { Write-Host 'Opened OpenRouter in your browser.' }
        }
        $code = Get-BuddyOpenRouterCallbackCode $listener $port $state
        $body = @{ code = $code; code_verifier = $verifier; code_challenge_method = 'S256' } | ConvertTo-Json -Compress
        $response = Invoke-WebRequest -UseBasicParsing -Uri "$exchangeOrigin/api/v1/auth/keys" -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 60 -MaximumRedirection 0
        $text = if ($response.Content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($response.Content) } else { [string]$response.Content }
        $json = ConvertFrom-Json -InputObject $text
        $key = ConvertTo-CleanKey ([string]$json.key)
        if (-not $key) { throw 'OpenRouter did not return an API key.' }
        return $key
    } catch {
        Write-BuddyCatch -Context 'signing in with OpenRouter' -ErrorRecord $_
        throw $_.Exception.Message
    } finally {
        $listener.Stop()
    }
}

function Invoke-BuddyOpenRouterSignIn {
    Write-Host ''
    Write-Host '1 Sign in with OpenRouter (recommended) - opens your browser, you approve, and buddy gets a key for your account'
    Write-Host '2 Paste an API key instead (Advanced)'
    if ((Read-Choice 'OpenRouter key' 2 1) -ne 1) { return '' }
    while ($true) {
        try {
            $key = Get-OpenRouterSignInKey
            Write-Host 'Signed in with OpenRouter.'
            return $key
        } catch {
            Write-Host "OpenRouter sign-in didn't finish: $($_.Exception.Message)"
            Write-Host '1 Try again'
            Write-Host '2 Paste an API key instead'
            if ((Read-Choice 'OpenRouter key' 2 1) -ne 1) { return '' }
        }
    }
}
