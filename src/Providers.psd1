@{
    Local = @{
        Features = 'Runs GGUF files from the Local Model Chat library. Fine-tune context, threads, batching, and GPU offload in the main window.'
        Performance = 'CPU or GPU acceleration depends on the selected llama.cpp build. Offloading more layers can help when the GPU has room.'
        Docs = 'https://github.com/ggml-org/llama.cpp/tree/master/tools/server'
    }
    Ollama = @{
        Features = 'Model catalog, streaming chat, automatic model loading, and an OpenAI-compatible API.'
        Performance = 'Throughput depends on the model, hardware acceleration, and how much of the model fits in GPU memory.'
        Docs = 'https://docs.ollama.com/api/openai-compatibility'
    }
    'LM Studio' = @{
        Features = 'Desktop model manager with local chat, an OpenAI-compatible model list, and on-demand model loading.'
        Performance = 'Compare speed with the same model and quantization. Context length, GPU offload, and the runtime affect results.'
        Docs = 'https://lmlocalModelChat.ai/docs/developer/openai-compat'
    }
    vLLM = @{
        Features = 'OpenAI-compatible serving with continuous batching and paged KV cache management.'
        Performance = 'Designed for GPU throughput across concurrent requests. Interactive speed also depends on model size and server load.'
        Docs = 'https://docs.vllm.ai/en/latest/'
    }
    'llama.cpp server' = @{
        Features = 'Connects to a separately started llama-server with streaming chat and a selectable GGUF model.'
        Performance = 'Build, quantization, GPU layers, and prompt length influence generation speed.'
        Docs = 'https://github.com/ggml-org/llama.cpp/tree/master/tools/server'
    }
    KoboldCpp = @{
        Features = 'Portable GGUF server with a desktop launcher, streaming chat, and configurable CPU or GPU offload.'
        Performance = 'Backend, GPU layers, and quantization are the main speed controls. The same model can run at different speeds on different backends.'
        Docs = 'https://koboldcpp.net/docs/troubleshooting/connection/'
    }
    Jan = @{
        Features = 'Desktop model manager with a local OpenAI-compatible API. Serve models you load in Jan.'
        Performance = 'Speed depends on Jan''s inference runtime, selected model, and hardware acceleration.'
        Docs = 'https://docs.jan.ai/desktop/api-server'
    }
    Lemonade = @{
        Features = 'Routes requests to supported CPU, GPU, or NPU backends and manages local models through a shared API.'
        Performance = 'A compatible backend and model determine which accelerator can be used.'
        Docs = 'https://lemonade-server.ai/docs/'
    }
    FastFlowLM = @{
        Features = 'Serves supported models on Ryzen AI NPUs with streaming chat and an OpenAI-compatible API.'
        Performance = 'Check its benchmark for your NPU generation and model. Context length and model size affect speed.'
        Docs = 'https://fastflowlm.com/docs/instructions/server/openapi/'
    }
    'Foundry Local' = @{
        Features = 'Microsoft local model catalog and an OpenAI-compatible endpoint. Model variants target supported Windows accelerators.'
        Performance = 'ONNX execution provider, hardware, and model variant affect throughput. The server port can change when it restarts.'
        Docs = 'https://learn.microsoft.com/en-us/azure/foundry-local/reference/reference-cli'
    }
    OpenAI = @{
        Label = 'OpenAI (ChatGPT API)'
        Cloud = $true
        BaseUrl = 'https://api.openai.com/v1'
        TokenLimit = 'max_completion_tokens'
        StreamUsage = $true
        Features = 'Hosted GPT models through the OpenAI Chat Completions API. Choose a chat-capable model available to your API project.'
        Performance = 'Model choice, reasoning effort, and context size affect time to first token and generation speed.'
        Docs = 'https://developers.openai.com/api/reference/resources/chat/subresources/completions/methods/create'
    }
    Gemini = @{
        Label = 'Google Gemini API'
        Cloud = $true
        BaseUrl = 'https://generativelanguage.googleapis.com/v1beta/openai'
        Features = 'Hosted Gemini models through Google''s Chat Completions compatibility endpoint. Use a Gemini API key from Google AI Studio.'
        Performance = 'Speed depends on the Gemini model, context length, and model configuration.'
        Docs = 'https://ai.google.dev/gemini-api/docs/openai'
    }
    'NVIDIA NIM' = @{
        Label = 'NVIDIA NIM API'
        Cloud = $true
        BaseUrl = 'https://integrate.api.nvidia.com/v1'
        Features = 'Hosted NVIDIA NIM chat endpoints for supported models. If model discovery is unavailable, paste the model ID from the NVIDIA catalog.'
        Performance = 'Throughput varies by model and NVIDIA endpoint.'
        Docs = 'https://docs.api.nvidia.com/nim/reference/llm-apis'
    }
    Groq = @{
        Label = 'Groq API'
        Cloud = $true
        BaseUrl = 'https://api.groq.com/openai/v1'
        TokenLimit = 'max_completion_tokens'
        Features = 'Hosted chat inference through Groq''s OpenAI-compatible API.'
        Performance = 'Model choice and service tier affect speed and request limits.'
        Docs = 'https://console.groq.com/docs/api-reference'
    }
    OpenRouter = @{
        Label = 'OpenRouter API'
        Cloud = $true
        BaseUrl = 'https://openrouter.ai/api/v1'
        Features = 'Routes chat requests to models from different providers through one API. Use the complete model ID, including its vendor prefix.'
        Performance = 'Latency and throughput depend on the model and the provider that serves the request.'
        Docs = 'https://openrouter.ai/docs/api_reference/overview'
    }
    DeepSeek = @{
        Label = 'DeepSeek API'
        Cloud = $true
        BaseUrl = 'https://api.deepseek.com'
        Features = 'Hosted DeepSeek chat and reasoning models through its OpenAI-compatible API.'
        Performance = 'Response time depends on model choice, reasoning mode, and prompt length.'
        Docs = 'https://api-docs.deepseek.com/'
    }
    Custom = @{
        Features = 'Connects to a server exposing OpenAI-compatible chat and model-list endpoints.'
        Performance = 'Speed depends on the server hardware, model, concurrent load, and network latency.'
        Docs = ''
    }
}
