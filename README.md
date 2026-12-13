# Llama Studio

Run local AI models with llama.cpp, on Windows. Llama Studio is two apps:

- **Llama Chat** (`Llama Chat\Llama Chat.bat`): load a model and chat with it.
- **Llama Explore** (`Llama Explore\Llama Explore.bat`): find, download and delete models, and install llama.cpp.

Each opens on its own, and Llama Chat's **Explore models** button opens Llama Explore. They share
one background service, which stops when both are closed. Closing Llama Chat also ejects the model.

To change the code, start with [ARCHITECTURE.md](ARCHITECTURE.md): it explains how the app is built
and where everything is.

## On a new computer

1. Put the `Llama Studio` folder inside an empty folder, e.g. `C:\Applications\llama\Llama Studio`
   (llama.cpp and the models will go next to it).
2. Double-click **Llama Chat.bat** in the `Llama Chat` folder. The first time, Llama Explore opens by itself on its **llama.cpp**
   tab: click **Install**. It picks the right build for your computer: for NVIDIA graphics cards the CUDA build
   that your driver supports (about 630 MB), for AMD or Intel Arc cards the Vulkan build, otherwise the
   processor-only build. It is checked before use, like an update.
3. Download a model in Llama Explore, then **Load** it in Llama Chat.

## What is where

```
llama/
├─ Llama Studio/            this app
│   ├─ Llama Chat/          Llama Chat: Llama Chat.bat, its pages and its part of the background service
│   ├─ Llama Explore/       Llama Explore: Llama Explore.bat, its pages and its part of the background service
│   ├─ Shared/              what both use: the background service's core, the app window, shared pages
│   └─ data/                your chats and settings (created by the app)
├─ models/                  the models: models\<author>\<model>\*.gguf
└─ llama-b<number>-bin-win-cuda-.../   llama.cpp, which runs the models
```

## Chatting (Llama Chat)

Pick a model at the top right and click **Load**. The pencil next to it gives the model a name of
your own (only in this list; the file keeps its name). Under the message box:

- **Thinking**: let the model think before it answers (models that support it)
- **Web**: let the model search the web and open web pages
- **Files**: let the model look into folders and read files, only in the folders listed in
  Settings > Files. It can never change anything.

The model can always use a calculator and knows the date and time.
You can attach pictures, PDF, Word and text files (button, Ctrl+V, or drag and drop),
edit your earlier messages, and click a chat's title to rename it.
When you switch to another chat and back, it opens where you were reading
(or at the latest message if you left it at the bottom); this lasts until the app is closed.
Long chats are summarized automatically when they no longer fit the model's memory
(the meter next to the send button shows how full it is).

## Getting models (Llama Explore)

Open **Llama Explore.bat** (in the `Llama Explore` folder), or click **Explore models** in Llama Chat's sidebar. The button also shows
download progress, and "New" when a newer llama.cpp is out.

- **Discover**: popular models, or search Hugging Face (English model names, e.g. "qwen"). Each model
  shows its size and what it can do (Vision, Tools, Thinking). Pick one to see its versions: size,
  quality, and whether it fits your graphics card ("Best for your PC" picks the biggest one that fits).
- **Downloads**: run in the background while either app is open, can be paused, and continue where
  they stopped (also after closing both apps). Models made of several parts, and the vision file of models that can see pictures,
  are downloaded with them.
- **On this computer**: delete models you no longer need.

Models that need a Hugging Face login (a few official ones) can't be downloaded yet.

## Updating llama.cpp

New kinds of models often need a newer llama.cpp. The **llama.cpp** tab in Llama Explore shows the build you have and
looks on GitHub for a newer one once a day, while either app is open (or with **Check now**). **Update** downloads it and checks
it before using it (its checksum must match, it must start and see your graphics card). It is used from
the next time you load a model. The build before it is kept: to go back, delete the newest
`llama-b<number>-...` folder. Tick "Install new versions by itself" to skip the Update click
(about 230 MB, at most once a day).

## Your chats and settings

Each chat is one file in `data\chats`; the **Chat files** button opens that folder.
Deleting a chat in the app moves its file to the Recycle Bin.
Settings are in `data\settings.json`.

To back up everything, close both apps and copy `data\chats` and `data\settings.json`.

## Safety

A model can be tricked by text it reads (a web page, a file, a model card) into trying to send
your data somewhere. The app stops that:

- Only the app's own pages can use the background service; a picture or link in an answer can't.
- The pages may only talk to this app and the model. Pictures from web addresses are never loaded
  by themselves: they become links you can choose to open.
- With **Web** and **Files** both on, every web search or web page asks you first and shows exactly
  what would be sent.
- The calculator runs in a sealed-off sandbox: no network, no files.

Details: "Security" in [ARCHITECTURE.md](ARCHITECTURE.md).

## Antivirus

Windows Defender may block `Shared\server\Server.ps1` as "malicious content". That is a false alarm
(a hidden PowerShell script that listens on a port looks like some malware to it).
If that happens, add this folder to Defender's exclusions:
Windows Security > Virus & threat protection > Manage settings > Exclusions.
