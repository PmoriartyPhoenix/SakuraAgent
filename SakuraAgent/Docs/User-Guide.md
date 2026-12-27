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

**Music** (the music-note button in the toolbar) — a separate window for learning piano and B♭ clarinet:

- **Play Along** — open a piece (a MusicXML or MIDI file, or one of the samples), press Listen, and play.
  Each note turns blue when it is right and red when it is wrong, missing or late. Set the tempo, the
  count-in, which hand, and "Wait for me" (the music waits for the right note).
- **Learn to Write** — a blank staff that listens and hints, but you place every note yourself by dragging
  from the palette. It never writes the piece for you.
- **Compose** — write your own piece. Drag notes, rests and marks from the gallery onto the staff. Tap a note
  to pick it, then use **Marks** to add or change dynamics, articulations, ornaments, ties, slurs and more (the
  menu only offers choices that fit). Right-click a gallery item to choose its option, for example the
  loudness or the time signature. Marks that last (hairpins, pedal, 8va) get longer or shorter with the − and +
  buttons. The gallery changes with the instrument; notes outside what it can play are marked red, never moved.
  Play it back, save it, or export it as MusicXML or MIDI. It never writes notes for you.
- **Tune** — a tuner with a reference tone and "Teach the note" lessons. The window suggests tuning first.
- **Find** — type a piece and press Find. A result marked **Open** is a score file on a trusted free site;
  SakuraAgent shows where it comes from and how big it is, and downloads it only after you agree. A result
  marked **Link only** opens in your browser. The site's license note is the site's, not checked here.
- **Scan** — read a photo or PDF of a printed page. This needs a separate program (the music reader,
  Audiveris), which is downloaded once after you accept its license. Reading is never perfect, so you check
  the result against the page before using it.
- **Transcribe** — shown only after you turn on *Allow automatic transcription* in Settings > Music. Record
  or choose a recording and get the notes as a score. It is worked out on this Mac and is a best guess:
  check it before you use it.

The microphone is used only while one of these parts is open. Closing the window, or leaving the part, stops it.
Settings > Music sets the starting tempo, count-in, hints, instrument and whether to suggest tuning.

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

**音楽（ツールバーの音符ボタン）** — ピアノと B♭ クラリネットを学ぶための別ウィンドウです。

- **一緒に演奏** — 曲（MusicXML または MIDI ファイル、またはサンプル）を開き、「聞く」を押して演奏します。
  合っている音は青、間違い・抜け・遅れは赤になります。テンポ、カウントイン、手（右・左）、
  「待っていて」（正しい音を弾くまで音楽が待つ）を設定できます。
- **書いて学ぶ** — 聞いてヒントをくれる白紙の五線です。音符はパレットからドラッグして自分で置きます。
  曲を代わりに書くことはありません。
- **作曲** — 自分の曲を書きます。ギャラリーから音符・休符・記号を五線へドラッグします。音符をタップして選び、
  「記号」から強弱、アーティキュレーション、装飾音、タイ、スラーなどを付けたり変えたりできます（メニューには
  合うものだけが出ます）。ギャラリーの項目を右クリックすると、強さや拍子記号などの選択肢を選べます。
  ヘアピン、ペダル、8va など続く記号は − と + で長さを変えられます。ギャラリーは楽器によって変わり、
  楽器の演奏できない音は赤で示され、動かされることはありません。再生、保存、MusicXML・MIDI の書き出しができます。
  音符を代わりに書くことはありません。
- **チューニング** — 基準音と「音を覚える」レッスン付きのチューナーです。ウィンドウは先にチューニングを勧めます。
- **探す** — 曲名を入力して「探す」を押します。**開く**と表示された結果は、信頼できる無料サイト上の楽譜ファイルです。
  提供元とサイズを表示し、同意した後にだけダウンロードします。**リンクのみ**はブラウザで開きます。
  ライセンスの表示はサイトのもので、こちらでは確認しません。
- **スキャン** — 印刷された楽譜の写真や PDF を読み取ります。別のプログラム（楽譜読み取り Audiveris）が必要で、
  ライセンスに同意すると一度だけダウンロードされます。読み取りは完全ではないので、使う前に必ず楽譜と見比べてください。
- **採譜** — 設定 > 音楽 で「自動採譜を許可する」をオンにしたときだけ表示されます。録音するか録音ファイルを選ぶと、
  音符が楽譜になります。この Mac 上で処理され、あくまで推測です。使う前に確認してください。

マイクは、これらの機能を開いている間だけ使われます。ウィンドウを閉じるか機能を切り替えると止まります。
設定 > 音楽 で、開始テンポ、カウントイン、ヒント、楽器、チューニングの提案を設定できます。
