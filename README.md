# Llama Studio

Run local AI models on your own computer with [llama.cpp](https://github.com/ggml-org/llama.cpp).
No cloud and no account: the models, your chats and your files stay on your computer.

Llama Studio is three small desktop apps:

- **Llama Chat**: load a model and chat with it. It reads pictures, PDF and Word files, can
  search the web and open web pages, and keeps chats and projects: a project
  is a folder of files that its chats may read.
- **Llama Explore**: find models on Hugging Face, download and delete them, and install or
  update llama.cpp (it picks the right build for your graphics card).
- **Llama Code**: run a model for coding agents (such as OpenCode) on an OpenAI-style address,
  `http://127.0.0.1:8081/v1`, with a dashboard that shows what the model is doing.

Each app is separate: its own window, background service and data. They share only the models
and llama.cpp. One model runs at a time on the whole computer, and an app never stops a model
that another app started.

## Screenshots

**Llama Chat**: a chat with a local model (Qwen4-35B-A3B on an RTX 5070), with code and maths shown nicely.

![Llama Chat](images/llama-chat.png)

**Llama Code**: the model for coding agents, with a dashboard of speed, memory and the last answers.

![Llama Code](images/llama-code.png)

**Llama Explore**: find models on Hugging Face, see which versions fit your computer, and download them.

![Llama Explore](images/llama-explore.png)

## Branches

The code is on the branches below. This branch, `main`, holds only this page and its pictures.

| Branch | For | Built with |
|---|---|---|
| [`win`](../../tree/win) | Windows 11 | Windows PowerShell 5.1 for the background services, WebView2 for the windows. Nothing to install. Has the newer look: white, gray and black, a welcome page, and the model list inside the message box. |
| [`linux-port`](../../tree/linux-port) | Linux Mint and Ubuntu | Python 3 for the background services, GTK and WebKitGTK for the windows. Nothing to install beyond what the desktop has. The same look as `win`. |

Both branches have the same pages and the same addresses (`/api/...`); only the parts that talk
to the operating system differ. To start, switch to a branch and read its `README.md`; to change
the code, read its `ARCHITECTURE.md`.

```
git clone https://github.com/yongkangh-ca/llama-studio.git
cd llama-studio
git switch win          (or: git switch linux-port)
```

Models (`models/`) and llama.cpp (`bin/`) are not in Git: they are far too big. Llama Explore
downloads them.

## History

Until 2026-12-19 `main` held the Windows version. That code and its history are still here:
`git log main` shows them, and the branch `win` starts from them.

## License

MIT (see `LICENSE`). The code branches also list the libraries they bundle, and their
licenses, in `THIRD-PARTY-NOTICES.md`.
