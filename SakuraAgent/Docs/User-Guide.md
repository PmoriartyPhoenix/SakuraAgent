# SakuraAgent — User Guide / 使い方ガイド

## English

SakuraAgent is a local chat assistant — everything it answers with runs on this Mac, not the
internet, using Ollama. Pick a mode at the top of the window depending on what you need:

- **General Helper** — everyday questions, computer how-tos, general chat. Can search the web when
  it needs current information (toggle this in Settings).
- **Website Helper** — step-by-step help building a Wix website. Upload a plan (a Markdown
  checklist file) with the "Upload Plan" button; a floating checklist window appears so you can
  follow along while working in your browser. Hover a step for extra guidance, or ask it a quick
  question right there.
- **Homework Helper** — gives hints, not answers. It asks what you've already tried and gives
  escalating hints rather than stating the final answer, even if asked directly.

**Which model answers you?** By default, SakuraAgent picks a model automatically based on your
question (math gets a reasoning-focused model, code gets a coding-focused model, and so on). The
model picker in the toolbar shows "Auto" when this is happening. If you'd rather always use one
specific model, pick it from that same menu — it'll stay selected until you switch back to Auto.

**If Ollama disconnects** mid-chat, a banner appears at the top of the window; it reconnects on its
own once Ollama is back up.

**Settings** (gear icon) — turn web search on or off per mode, set a custom search server address,
and check for Ollama/model updates.

---

## 日本語

SakuraAgentはローカルで動くチャットアシスタントです。インターネットではなく、このMac上のOllamaを
使って回答します。画面上部のモードから、やりたいことに合わせて選んでください。

- **General Helper（一般ヘルパー）** — 日常の質問やパソコンの使い方、普通の会話向けです。最新情報が
  必要なときはウェブ検索を使うこともできます（設定でオン・オフを切り替え可能）。
- **Website Helper（ウェブサイトヘルパー）** — Wixでのウェブサイト作成を一歩ずつサポートします。
  「プランをアップロード」ボタンでMarkdown形式のチェックリストを読み込むと、フローティングの
  チェックリストウィンドウが表示され、ブラウザで作業しながら進められます。各ステップにマウスを
  乗せると追加のガイダンスが表示され、その場で質問することもできます。
- **Homework Helper（宿題ヘルパー）** — 答えそのものではなく、ヒントを出します。すでに試したことを
  聞いた上で、段階的にヒントを出します。直接答えを聞かれても、最終的な答えは教えません。

**どのモデルが答えているの？** 通常は、質問の内容に応じて自動的に最適なモデルが選ばれます（数学には
推論が得意なモデル、プログラミングにはコードが得意なモデルなど)。ツールバーのモデル選択メニューに
「Auto」と表示されているときは自動選択中です。特定のモデルを常に使いたい場合は、同じメニューから
選んでください。「Auto」に戻すまでそのモデルが使われます。

**Ollamaとの接続が切れた場合**、ウィンドウ上部にバナーが表示されます。Ollamaが復旧すると自動的に
再接続されます。

**設定（歯車アイコン）** — モードごとにウェブ検索のオン・オフを切り替えたり、検索サーバーのアドレス
を指定したり、Ollama・モデルの更新を確認したりできます。
