param($Listener, $ValidKey, $Requests, $Replies)

function Read-HeaderLine($Stream) {
    $line = [Text.StringBuilder]::new()
    while (($byte = $Stream.ReadByte()) -ge 0) {
        if ($byte -eq 10) { return $line.ToString() }
        if ($byte -ne 13) { $null = $line.Append([char]$byte) }
    }
    throw 'The fixture connection closed in the HTTP headers.'
}

while ($true) {
    try { $client = $Listener.AcceptTcpClient() } catch { break }
    try {
        $stream = $client.GetStream()
        $method, $path, $version = (Read-HeaderLine $stream) -split ' '
        $headers = @{}
        while ($line = Read-HeaderLine $stream) {
            $name, $value = $line -split ':', 2
            $headers[$name] = $value.Trim()
        }
        if ($headers.Expect -eq '100-continue') {
            $continue = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 100 Continue`r`n`r`n")
            $stream.Write($continue, 0, $continue.Length)
        }
        $body = $null
        if ([int]$headers['Content-Length']) {
            $bytes = [byte[]]::new([int]$headers['Content-Length'])
            for ($offset = 0; $offset -lt $bytes.Length; $offset += $read) {
                $read = $stream.Read($bytes, $offset, $bytes.Length - $offset)
                if (-not $read) { throw 'Incomplete HTTP body in fixture.' }
            }
            $body = ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($bytes))
        }
        $valid = $headers.Authorization -ceq "Bearer $ValidKey"
        $Requests.Enqueue([pscustomobject]@{
            Method = $method
            Path = $path
            Valid = $valid
            Body = $body
        })
        $reply = $null
        $content = '{"choices":[{"message":{"role":"assistant","content":"OK"}}]}'
        $status = 200
        $type = 'application/json'
        $retryHeader = ''
        if ($method -ceq 'POST' -and $path -ceq '/api/v1/auth/keys') {
            if ($Replies.TryDequeue([ref]$reply)) {
                $status = $reply.Status
                if ($status -ge 400) { $content = '{"error":{"message":"Fixture provider error."}}' }
                else { $content = ConvertTo-Json @{ key = $ValidKey } -Compress }
            } else {
                $content = ConvertTo-Json @{ key = $ValidKey } -Compress
            }
        } elseif (-not $valid) {
            $status = 401
            $content = '{"error":{"message":"The supplied key is invalid."}}'
        } elseif ($method -ceq 'GET' -and $path.EndsWith('/models')) {
            $content = '{"data":[]}'
            switch ($path) {
                '/v1/other/models' {
                    $ids = @('chat-2', 'a/b', 'fixture-chat', 'chat', 'a.b', 'a-b-2', 'a-b', 'Fixture-chat', 'CHAT')
                    $ids += 'A_' + [char]0x03B2 + [char]::ConvertFromUtf32(0x1D7D9) + [char]::ConvertFromUtf32(0x1F680)
                    $ids += 'EMbed', 'TtS', 'WHISper', 'OCR', 'Moderation', 'IMage', 'Audio', 'RealTime' | ForEach-Object { "0-$_-v1" }
                    $ids += 35..1 | ForEach-Object { 'm{0:00}' -f $_ }
                    $content = ConvertTo-Json @{data = @($ids | ForEach-Object { @{id = $_} })} -Compress
                }
                '/v1/unavailable/models' {
                    $status = 503
                    $content = '{"error":{"message":"Model list unavailable."}}'
                }
            }
        } elseif ($Replies.TryDequeue([ref]$reply)) {
            $status = $reply.Status
            if ($reply.ContainsKey('RetryAfter')) {
                $retryHeader = "Retry-After: $($reply.RetryAfter)`r`n"
            }
            if ($reply.Status -ge 400) {
                $content = '{"error":{"message":"Fixture provider error."}}'
            }
            switch ($reply.Body) {
                'Html' {
                    $type = 'text/html'
                    $content = '<html><body>Sign in</body></html>'
                }
                'WithoutChoices' { $content = '{"message":"OK"}' }
                'EmptyChoices' { $content = '{"choices":[]}' }
                'ObjectChoices' { $content = '{"choices":{"message":"OK"}}' }
            }
        } elseif ($body.model -eq 'no-tools' -and $body.tools) {
            $status = 400
            $content = '{"error":{"message":"Unsupported tools."}}'
        }
        $bytes = [Text.Encoding]::UTF8.GetBytes($content)
        $head = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $status Fixture`r`nContent-Type: $type`r`nContent-Length: $($bytes.Length)`r`n${retryHeader}Connection: close`r`n`r`n")
        $stream.Write($head, 0, $head.Length)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $client.Dispose()
    }
}
