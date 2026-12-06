# Local Model Chat

A Windows launcher for your local GGUF models: download models, run them with
[llama.cpp](https://github.com/ggml-org/llama.cpp)'s `llama-server`, and open
them in OpenCode or the built-in chat.

![Local Model Chat launcher](assets/launcher.png)
*Launcher*

![Local Model Chat chat](assets/chat.png)
*Chat*

## Run

```powershell
powershell -ExecutionPolicy Bypass -File .\LocalModelChat.ps1
```

Pick a model, then **Start Model and OpenCode**, **Start Server Only**, or
**Open Chat**. The server exposes an OpenAI-compatible API at
`http://127.0.0.1:<port>/v1` (copyable from the launcher).

Headless smoke test (expects a tuned Gemma model and the OpenCode CLI):

```powershell
.\LocalModelChat.ps1 -Check
```

## Requirements

- Windows with Windows PowerShell (WPF UI)
- A `llama-server.exe` — Settings can install one, or point it at an existing
  executable
- The OpenCode CLI, for the OpenCode launch button
- GGUF models in `%APPDATA%\Atomic Chat\data\llamacpp\models` (the launcher
  reuses Atomic Chat's model library and installed llama.cpp runtime), or pick
  any `.gguf` with **Browse** / download one with **Download**

No installation or dependencies to restore — it's plain PowerShell + XAML.

## License

[MIT](LICENSE) © theonlyasdk

