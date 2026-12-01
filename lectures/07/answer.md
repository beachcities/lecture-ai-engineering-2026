# 第7回 解答

## 演習

<!-- アカウント ID・メールアドレス・トークン・パスワード・画面の URL は書かないでください。`aws sts get-caller-identity` の `Arn` にはメールアドレスが含まれるので貼りません。plan は、problem.md の STEP 3 の手順 5 のコマンド（`terraform show -no-color day7.tfplan | sed ...`）の結果から貼ります。終わらなかった STEP は、空欄のままでかまいません。 -->

- STEP 3 の plan の最後の行：`Plan: 36 to add, 0 to change, 0 to destroy.`
- STEP 3 の plan のうち、`aws_lambda_function.chat` のブロック（`# aws_lambda_function.chat will be created` の行から、対応する `}` まで）：

```text
  # aws_lambda_function.chat will be created
  + resource "aws_lambda_function" "chat" {
      + architectures                  = (known after apply)
      + arn                            = (known after apply)
      + code_sha256                    = (known after apply)
      + filename                       = "./.build/chat_lambda.zip"
      + function_name                  = "simplechat-chat"
      + handler                        = "index.lambda_handler"
      + id                             = (known after apply)
      + invoke_arn                     = (known after apply)
      + last_modified                  = (known after apply)
      + memory_size                    = 128
      + package_type                   = "Zip"
      + publish                        = false
      + qualified_arn                  = (known after apply)
      + qualified_invoke_arn           = (known after apply)
      + region                         = "us-east-1"
      + reserved_concurrent_executions = -1
      + response_streaming_invoke_arn  = (known after apply)
      + role                           = (known after apply)
      + runtime                        = "python3.14"
      + signing_job_arn                = (known after apply)
      + signing_profile_version_arn    = (known after apply)
      + skip_destroy                   = false
      + source_code_hash               = "97za2F2JQ5p2DkQFhVZZKgsRebHPG5rElraaqnXIPoM="
      + source_code_size               = (known after apply)
      + tags_all                       = {
          + "Environment" = "Dev"
          + "ManagedBy"   = "Terraform"
          + "Project"     = "simplechat"
        }
      + timeout                        = 30
      + version                        = (known after apply)

      + environment {
          + variables = {
              + "MODEL_ID"                = "us.amazon.nova-lite-v1:0"
              + "SHARED_BEDROCK_ROLE_ARN" = "arn:aws:iam::<ACCOUNT_ID>:role/simplechat-shared-bedrock"
            }
        }

      + ephemeral_storage (known after apply)

      + logging_config (known after apply)

      + tracing_config (known after apply)
    }
```

- STEP 4 の apply の最後の行：apply は成功し、`terraform state list` で管理対象のリソースが 36 件（data を除く）あることを確かめた。apply の最後の行そのものは、記録の取り方の誤りで `lectures/07/logs/` に残らなかった
- STEP 4 の `cloudfront_distribution_id`：`E37CD227FRHGFR`
- STEP 5 のログイン前の API の結果（`curl` の 1 行目）：`HTTP/2 401`
- STEP 5 の Lambda のログ（STEP 5 の手順 7 のコマンドで表示された行。`?Switching` を加えた）：

```text
2026-12-01T06:58:34.720000+00:00 2026/12/01/[$LATEST]0f9197b4e0424d2dbc7ae7c18939d9d7 Using model: us.amazon.nova-lite-v1:0
2026-12-01T06:58:36.982000+00:00 2026/12/01/[$LATEST]0f9197b4e0424d2dbc7ae7c18939d9d7 Switching to the shared Bedrock role (temporary, for lecture 7): arn:aws:iam::<ACCOUNT_ID>:role/simplechat-shared-bedrock
2026-12-01T06:58:38.196000+00:00 2026/12/01/[$LATEST]0f9197b4e0424d2dbc7ae7c18939d9d7 Bedrock response: {"output": {"message": {"content": [{"text": "クラウドは、インターネットを通じて共有されるリソースやサービスの集合体です。"}], "role": "assistant"}}, "stopReason": "end_turn", "usage": {"inputTokens": 15, "outputTokens": 23, "totalTokens": 38, "cacheReadInputTokenCount": 0, "cacheWriteInputTokenCount": 0}}
2026-12-01T06:58:38.200000+00:00 2026/12/01/[$LATEST]0f9197b4e0424d2dbc7ae7c18939d9d7 REPORT RequestId: 99318732-6323-4b30-a8e4-<ACCOUNT_ID>	Duration: 5372.37 ms	Billed Duration: 5718 ms	Memory Size: 128 MB	Max Memory Used: 92 MB	Init Duration: 344.75 ms
```

- 気づき・疑問：
  - 自分のアカウントの Bedrock は `ThrottlingException`（`Too many tokens per day`）で使えず、ログのとおり共有の Bedrock に切り替わって回答が返った。最初の 1 回の 5.4 秒には、コールドスタート（Init 345 ms）と、自分の Bedrock の呼び出しが失敗するまでの時間が含まれる
  - 伏せ字の規則（12 桁の数字を `<ACCOUNT_ID>` にする）が、`REPORT` の行の RequestId の末尾 12 桁にも当たっている。アカウント ID ではない
  - アプリの画面で、仮パスワードから新しいパスワードに変えた直後に、サインインの画面に戻った。新しいパスワードでは入れず、仮パスワードでもう一度サインインして変更し直したら入れた。1 回目は変更が確定していなかったと思われる（原因は確かめていない）

## 宿題

<!-- 基礎・実装・発展1・発展2のどれか1つに取り組めば完了です。 -->

- 取り組んだレベル：基礎、実装
- やったこと：演習の STEP 1〜5 を通し、基礎の 4 項目を記録した。続けて、モデルを Nova Lite から Nova Micro に変える変更を 1 か所入れ、plan の差分を読んでから再デプロイし、同じ質問で前後を比べ、元に戻した
- 基礎の記録（動作・公開範囲・構成・月額試算。実装・発展1・発展2 は下の欄に書きます）：
  - **動作**：2026-12-01 06:58（UTC）に、画面から「クラウドとは何ですか？一文で答えてください。」を送った。モデルは `us.amazon.nova-lite-v1:0`（共有の Bedrock 経由）、入力 15 トークン・出力 23 トークン、Lambda の実行時間 5,372 ms（コールドスタートを含む）、メモリ使用 92 MB／128 MB
  - **公開範囲**：画面（CloudFront の URL）は、URL を知っていれば誰でも開ける。API はログインしないと使えず、トークンなしの `curl` は 401 になる（API Gateway の Cognito オーソライザーが返し、Lambda は呼ばれない）。サインアップの画面はなく、ログインできるのは `allowed_emails` に書いた 1 アドレスだけ。ログインしないと、質問を送ることも回答を受け取ることもできない
  - **構成**（`terraform state list` から）：

    | 役割 | リソース |
    |---|---|
    | 画面の配信（CDN） | `aws_cloudfront_distribution.website`、`aws_cloudfront_origin_access_control.website` |
    | 画面ファイルの保存 | `aws_s3_bucket.website`、`aws_s3_bucket_policy.website`、`aws_s3_bucket_public_access_block.website`、`aws_s3_object.index_html`・`config_js`・`frontend[...]`（CSS・JS） |
    | 利用者の認証 | `aws_cognito_user_pool.chatbot`、`aws_cognito_user_pool_client.chatbot`、`aws_cognito_user.allowed[0]` |
    | API の入口 | `aws_api_gateway_rest_api.chatbot`、`aws_api_gateway_authorizer.cognito`、`aws_api_gateway_method.chat_post`、`aws_api_gateway_integration.chat_post`、`aws_api_gateway_stage.prod` ほか |
    | アプリの処理 | `aws_lambda_function.chat`、`aws_lambda_permission.api_gateway`、`aws_iam_role.chat_lambda` |
    | 回答の生成 | `aws_iam_role_policy.chat_lambda_bedrock`（`bedrock:InvokeModel`・`InvokeModelWithResponseStream`。Bedrock 自体は Terraform の管理外） |
    | ログ | `aws_cloudwatch_log_group.chat_lambda` |

  - **月額試算**（推論のみ）：
    - 前提：利用者 100 人 × 1 日 10 回 × 20 日 ＝ 20,000 回／月。1 回あたり入力 15・出力 23 トークン（今回のログの値。会話を続けないとき）
    - 単価：Amazon Nova Lite、入力 $0.06・出力 $0.24（100 万トークンあたり。講義スライド p.95 の値で、料金ページは自分では開いていない）
    - 計算：20,000 ×（15 × 0.06 ＋ 23 × 0.24）÷ 1,000,000 ＝ **約 $0.13／月**
    - 講義の例（入力 2,000・出力 500 トークン）で同じ回数なら $4.80／月。会話を続けると履歴が入力に積み上がるので、実際の入力は 15 トークンより大きくなる
    - Lambda・API Gateway・CloudFront・S3・CloudWatch Logs の料金は、単価を確かめていないので計算していない
- AI ツールを使った箇所と、自分で確かめた範囲：
  - AI（Claude）が、演習の手順を通しで実行するスクリプト `lectures/07/run_lec07.sh` を書き、ログからこの `answer.md` を下書きした。スクリプトは、plan が「36 件の作成だけ」、実装の plan が「`aws_lambda_function.chat` の更新だけ」のときに限って apply し、それ以外は止まるように作った
  - 自分で行ったのは、AWS アクセスポータルの初回ログイン、CLI のログインの許可、アプリの画面でのサインインとパスワードの変更、質問の送信、回答の確認
  - 自分で確かめたのは、画面にログインして回答が返ったこと。plan の中身は、AI が記録したログ（`lectures/07/logs/`）を後から読んだ
- 気づき・疑問：
  - 講義の「人も AI も本番を直接更新しない」に対して、演習では自分の端末から直接 apply している。今回のスクリプトでは、plan の件数と変わるリソースを条件にして機械的に止める形にしたが、本来はこの確認を CI/CD と承認の側に置くのだと理解した

### 実装 の記録

<!-- 実装に取り組んだ場合だけ書きます。 -->

- 変更したところと理由：`terraform.tfvars` の `model_id` を `us.amazon.nova-lite-v1:0` から `us.amazon.nova-micro-v1:0` に変えた。講義のクイズ 5 でモデルによって料金が大きく違うことを見たので、より小さいモデルで回答がどう変わるかを確かめるため
- plan の差分（最後の行と、変わるリソース）：`Plan: 0 to add, 1 to change, 0 to destroy.`。変わるのは `aws_lambda_function.chat` の環境変数だけ

```text
  # aws_lambda_function.chat will be updated in-place
  ~ resource "aws_lambda_function" "chat" {
      ~ environment {
          ~ variables = {
              ~ "MODEL_ID"                = "us.amazon.nova-lite-v1:0" -> "us.amazon.nova-micro-v1:0"
```

- 変更の前後の結果（同じ質問での違い）：質問は「クラウドとは何ですか？一文で答えてください。」。`aws lambda invoke` で同じ本文を送った

  | | 回答 | 出力トークン | Lambda の実行時間 |
  |---|---|---|---|
  | 変更前 Nova Lite | クラウドは、インターネットを通じてリモートサーバー上でデータやアプリケーションを管理・提供するサービスの総称です。 | 30 | 575 ms（起動済み） |
  | 変更後 Nova Micro | クラウドは、インターネットを通じて共有される、遠隔地で管理されるコンピューターリソースやサービスの総称で、データの保存、処理、アプリケーションの利用などを効率的に提供します。 | 47 | 5,156 ms（コールドスタートと共有の Bedrock への切り替えを含む） |

  - どちらも一文で答えたが、Nova Micro のほうが長く、出力トークンが 1.6 倍になった。小さいモデルでも、回答が長くなると出力の料金がその分増える
  - 実行時間は条件がそろっていない。変更で Lambda の新しい実行環境が作られ、コールドスタートと、自分の Bedrock が失敗してから共有に切り替える時間が加わった。モデルの速さの比較にはなっていない
- 戻し方（実際に戻した場合はその結果）：`model_id` を `us.amazon.nova-lite-v1:0` に戻し、plan と apply をした。plan から apply の完了まで 35 秒。戻した後の `terraform plan -detailed-exitcode` は終了コード 0（差分なし）

### 発展1 の記録

<!-- 発展1 に取り組んだ場合だけ書きます。API キーは書きません。 -->

- 接続先と、使ったモデル：
- API の仕様（認証・リクエストとレスポンスの形）：
- API キーの渡し方：
- 観測した失敗と、その原因・修正の根拠：
- 動作の結果（Lambda のログなど）：

### 発展2 の記録

<!-- 発展2 に取り組んだ場合だけ書きます。plan やログは、必要な部分を貼り付けてかまいません（アカウント ID・メールアドレスは伏せます。plan は STEP 3 の手順 5 のコマンドの結果から貼ります）。 -->

- 2-1 判断の基準（Green を出す前に決めたもの）：
- 2-1 Green の変更：
- 2-1 各段階の plan の最後の行（エイリアス化・カナリア・切り替え・切り戻し）：
- 2-1 カナリアの結果（バージョンごとの回数、ログで見た違い）：
- 2-1 切り替えたか、切り戻したか、その理由：
- 2-1 切り戻しにかかった時間：
- 2-1 Terraform を通さずに切り戻したときの plan と、どちらにそろえたか：
- 2-2 使った AI と、指示（貼り付け）：
- 2-2 ① デプロイの報告と、自分の判断：
- 2-2 ② カナリアの状況の報告と、自分の判断：
- 2-2 ③ 切り替えの報告と、自分の判断：
- 2-2 AI の誤り・ルールに反した動き、自分で行った 2-1 との違い：

## 片付け

<!-- 宿題まで書き終え、もう AWS を使わないと決めたときに片付けて、この欄を書いて push します。
     期限を過ぎても発展を続ける場合は「後で行う」を選んで予定の時期を書き、片付けたらこの欄を書き直して push します。 -->

- 片付けの状況：後で行う（予定の時期：2026-12-07 の提出期限まで。発展に取り組むかを決めてから片付ける）
- `terraform destroy` の最後の行：
- state 用のバケットの削除（`delete-state-bucket.sh` の最後の行。バケット名に含まれるアカウント ID は伏せます）：
