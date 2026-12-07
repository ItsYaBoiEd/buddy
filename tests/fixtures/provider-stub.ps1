param($Listener, $ValidKey, $Requests, $Replies)

while ($Listener.IsListening) {
    try { $context = $Listener.GetContext() } catch { break }
    try {
        $request = $context.Request
        $body = $null
        if ($request.HasEntityBody) {
            $reader = [IO.StreamReader]::new($request.InputStream, $request.ContentEncoding)
            try { $body = ConvertFrom-Json -InputObject $reader.ReadToEnd() } finally { $reader.Dispose() }
        }
        $valid = $request.Headers['Authorization'] -ceq "Bearer $ValidKey"
        $Requests.Enqueue([pscustomobject]@{
            Method = $request.HttpMethod
            Path = $request.Url.AbsolutePath
            Valid = $valid
            Body = $body
        })
        $reply = $null
        $content = '{"choices":[{"message":{"role":"assistant","content":"OK"}}]}'
        $context.Response.ContentType = 'application/json'
        if (-not $valid) {
            $context.Response.StatusCode = 401
            $content = '{"error":{"message":"The supplied key is invalid."}}'
        } elseif ($request.HttpMethod -ceq 'GET' -and $request.Url.AbsolutePath.EndsWith('/models')) {
            $content = '{"data":[]}'
            switch ($request.Url.AbsolutePath) {
                '/v1/other/models' {
                    $ids = @('chat-2', 'a/b', 'fixture-chat', 'chat', 'a.b', 'a-b-2', 'a-b', 'Fixture-chat', 'CHAT')
                    $ids += 'A_' + [char]0x03B2 + [char]::ConvertFromUtf32(0x1D7D9) + [char]::ConvertFromUtf32(0x1F680)
                    $ids += 'EMbed', 'TtS', 'WHISper', 'OCR', 'Moderation', 'IMage', 'Audio', 'RealTime' | ForEach-Object { "0-$_-v1" }
                    $ids += 35..1 | ForEach-Object { 'm{0:00}' -f $_ }
                    $content = ConvertTo-Json @{data = @($ids | ForEach-Object { @{id = $_} })} -Compress
                }
                '/v1/unavailable/models' {
                    $context.Response.StatusCode = 503
                    $content = '{"error":{"message":"Model list unavailable."}}'
                }
            }
        } elseif ($Replies.TryDequeue([ref]$reply)) {
            $context.Response.StatusCode = $reply.Status
            if ($reply.ContainsKey('RetryAfter')) {
                $context.Response.Headers['Retry-After'] = [string]$reply.RetryAfter
            }
            if ($reply.Status -ge 400) {
                $content = '{"error":{"message":"Fixture provider error."}}'
            }
            switch ($reply.Body) {
                'Html' {
                    $context.Response.ContentType = 'text/html'
                    $content = '<html><body>Sign in</body></html>'
                }
                'WithoutChoices' { $content = '{"message":"OK"}' }
                'EmptyChoices' { $content = '{"choices":[]}' }
                'ObjectChoices' { $content = '{"choices":{"message":"OK"}}' }
            }
        } elseif ($body.model -eq 'no-tools' -and $body.tools) {
            $context.Response.StatusCode = 400
            $content = '{"error":{"message":"Unsupported tools."}}'
        }
        $bytes = [Text.Encoding]::UTF8.GetBytes($content)
        $context.Response.ContentLength64 = $bytes.Length
        $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    } finally {
        $context.Response.Close()
    }
}
