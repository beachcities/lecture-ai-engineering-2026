#!/usr/bin/env bash
# 第7回 演習・宿題（基礎＋実装）を、人の操作が要る 2 か所だけ止めて通しで実行する。
#   人の操作 1：AWS のログイン（表示された URL をブラウザで開き、コードを確かめて許可する）
#   人の操作 2：アプリの画面にログインし、決めた質問を 1 つ送る
# 使い方（リポジトリ直下、lec07 ブランチで）：
#   bash lectures/07/run_lec07.sh
# 記録は lectures/07/logs/ に、アカウント ID・メールアドレス・URL を伏せて保存し、commit・push する。
set -uo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"
LOG_DIR="$REPO_ROOT/lectures/07/logs"
mkdir -p "$LOG_DIR"
rm -f "$LOG_DIR"/*.txt   # やり直したときに、前回の記録を重ねないため
export AWS_PROFILE=lecture-practical-ai-engineering
export AWS_REGION=us-east-1
export PATH="$HOME/.local/bin:$PATH"
QUESTION="クラウドとは何ですか？一文で答えてください。"
TF_DIR="$REPO_ROOT/simplechat/terraform"

# 伏せ字：アカウント ID・メールアドレス・公開 URL・ユーザープール ID・クライアント ID
mask() {
  sed -E \
    -e 's/[0-9]{12}/<ACCOUNT_ID>/g' \
    -e 's/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/<EMAIL>/g' \
    -e 's#https://[a-z0-9]+\.cloudfront\.net#<CLOUDFRONT_URL>#g' \
    -e 's#[a-z0-9]+\.cloudfront\.net#<CLOUDFRONT_HOST>#g' \
    -e 's#https://[a-z0-9]+\.execute-api\.[a-z0-9-]+\.amazonaws\.com#<API_URL>#g' \
    -e 's#[a-z0-9]{10}\.execute-api#<API_ID>.execute-api#g' \
    -e 's/us-east-1_[A-Za-z0-9]+/<USER_POOL_ID>/g' \
    -e 's/"[a-z0-9]{26}"/"<CLIENT_ID>"/g'
}
# 画面には進み具合と、人の操作が要るところだけを出す。詳しい出力は ~/lec07_run_raw.txt（伏せる前。commit しない）
exec 3>&1
exec >>"$HOME/lec07_run_raw.txt" 2>&1
say() { echo "$*" >&3; echo "$*"; }
step() { echo; echo "===== $(date '+%F %T') $* ====="; }
phase() { echo "[$1/3] $2" >&3; }
die() { say "!! $*"; say "!! 詳しい出力は ~/lec07_run_raw.txt にあります。"; exit 1; }
log() { mask | tee -a "$LOG_DIR/$1"; }

phase 1 "準備とログイン（2〜3 分）"
step "0. 第7回の教材を取り込む（lec07 ブランチ）"
git switch lec07 2>/dev/null || true
if [ ! -d simplechat ]; then
  git fetch https://github.com/matsuolab/lecture-ai-engineering-2026.git main
  git -c user.name="$(git config user.name || echo lec07)" -c user.email="$(git config user.email || echo lec07@users.noreply.github.com)" merge --no-edit FETCH_HEAD || die "取り込みで衝突しました。ここで止めます。"
fi
ls simplechat >/dev/null || die "simplechat がありません。"

step "1. 道具をそろえる（Terraform 1.17.2・AWS CLI v2。Rebuild Container の代わり）"
mkdir -p "$HOME/.local/bin"
if ! command -v terraform >/dev/null; then
  curl -fsSL -o /tmp/tf.zip https://releases.hashicorp.com/terraform/1.17.2/terraform_1.17.2_linux_amd64.zip
  python3 -c "import zipfile;zipfile.ZipFile('/tmp/tf.zip').extract('terraform','$HOME/.local/bin')"
  chmod +x "$HOME/.local/bin/terraform"
fi
if ! command -v aws >/dev/null; then
  curl -fsSL -o /tmp/awscli.zip https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip
  rm -rf /tmp/awscli && python3 -c "import zipfile;zipfile.ZipFile('/tmp/awscli.zip').extractall('/tmp/awscli')"
  chmod -R +x /tmp/awscli/aws
  /tmp/awscli/aws/install -i "$HOME/.local/aws-cli" -b "$HOME/.local/bin" --update
fi
terraform version | head -1 | log 01_tools.txt
aws --version | log 01_tools.txt
node --version | log 01_tools.txt

step "2. AWS にログインする（人の操作 1）"
mkdir -p "$HOME/.aws"
touch "$HOME/.aws/config"
if ! grep -q "^\[sso-session aie-sso\]" "$HOME/.aws/config"; then
  cat >> "$HOME/.aws/config" <<'EOF'

[sso-session aie-sso]
sso_start_url = https://d-9567b5c296.awsapps.com/start
sso_region = ap-northeast-1
sso_registration_scopes = sso:account:access
EOF
fi
if ! aws sts get-caller-identity >/dev/null 2>&1; then
  say ""
  say ">>> 下に出る URL をブラウザで開き、コードを確かめて「許可」を押してください。許可すると自動で進みます。"
  env -u AWS_PROFILE aws sso login --sso-session aie-sso --use-device-code >&3 2>&3 || die "ログインできませんでした。"
  TOKEN="$(python3 - <<'PY'
import glob, json, os
best = None
for f in glob.glob(os.path.expanduser("~/.aws/sso/cache/*.json")):
    try:
        d = json.load(open(f))
    except Exception:
        continue
    if d.get("accessToken") and "d-9567b5c296" in d.get("startUrl", ""):
        if best is None or os.path.getmtime(f) > os.path.getmtime(best[0]):
            best = (f, d["accessToken"])
print(best[1] if best else "")
PY
)"
  ACCT="$(env -u AWS_PROFILE aws sso list-accounts --access-token "$TOKEN" --region ap-northeast-1 --query 'accountList[0].accountId' --output text --no-cli-pager)"
  ROLE="$(env -u AWS_PROFILE aws sso list-account-roles --access-token "$TOKEN" --account-id "$ACCT" --region ap-northeast-1 --query 'roleList[0].roleName' --output text --no-cli-pager)"
  [ -n "$ACCT" ] && [ "$ACCT" != "None" ] || die "アカウントを取得できませんでした。"
  if ! grep -q "^\[profile lecture-practical-ai-engineering\]" "$HOME/.aws/config"; then
    cat >> "$HOME/.aws/config" <<EOF

[profile lecture-practical-ai-engineering]
sso_session = aie-sso
sso_account_id = ${ACCT}
sso_role_name = ${ROLE}
region = us-east-1
output = json
EOF
  fi
fi
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)" || die "実行先を確かめられません。"
CALLER_ARN="$(aws sts get-caller-identity --query Arn --output text)"
case "$CALLER_ARN" in
  *AWSReservedSSO_Student_*) echo "ロール：AWSReservedSSO_Student_（確認済み）" | log 02_login.txt ;;
  *) die "想定外のロールです。ここで止めます。" ;;
esac
EMAIL="${CALLER_ARN##*/}"
case "$EMAIL" in
  *@*) ;;
  *) printf "ログインに使うメールアドレスを入力してください: " >&3; read -r EMAIL ;;
esac
echo "アカウント ID：$ACCOUNT_ID（ログには伏せて残す）" | log 02_login.txt

step "3. Bedrock を呼べるか確かめる（エラーでも進む）"
aws bedrock-runtime converse --model-id us.amazon.nova-lite-v1:0 \
  --messages '[{"role":"user","content":[{"text":"Hello"}]}]' \
  --query 'output.message.content[0].text' --output text 2>&1 | log 03_bedrock.txt

phase 2 "デプロイ（5〜8 分）"
step "4. state の保存先を作り、画面をビルドする"
./simplechat/scripts/setup-state-bucket.sh 2>&1 | log 04_state.txt
( cd simplechat/frontend && npm ci --no-audit --no-fund && npm run build ) 2>&1 | tail -15 | log 04_build.txt
ls simplechat/frontend/build/index.html || die "ビルドできていません。"

step "5. 設定値を書き、plan を作る"
cd "$TF_DIR"
cp terraform.tfvars.example terraform.tfvars
sed -i -E "s|^# allowed_account_ids = .*|allowed_account_ids = [\"${ACCOUNT_ID}\"]|" terraform.tfvars
sed -i -E "s|^allowed_emails = .*|allowed_emails = [\"${EMAIL}\"]|" terraform.tfvars
grep -E "^(allowed_account_ids|allowed_emails|model_id)" terraform.tfvars | log 05_tfvars.txt
terraform init -input=false -backend-config=backend.hcl 2>&1 | tail -20 | log 05_init.txt
terraform fmt -check 2>&1 | log 05_fmt.txt; echo "fmt 終了コード: ${PIPESTATUS[0]}" | log 05_fmt.txt
terraform validate 2>&1 | log 05_validate.txt
terraform plan -input=false -out=day7.tfplan 2>&1 | tail -3 | log 05_plan_tail.txt
terraform show -no-color day7.tfplan | log 05_plan_show.txt >/dev/null
PLAN_LINE="$(terraform show -no-color day7.tfplan | grep -E '^Plan:')"
echo "$PLAN_LINE" | log 05_plan_line.txt
awk '/# aws_lambda_function.chat will be created/{f=1} f{print} f&&/^    }$/{exit}' "$LOG_DIR/05_plan_show.txt" > "$LOG_DIR/05_plan_lambda.txt"
grep -n -A12 'aws_iam_role_policy.chat_lambda_bedrock will be created' "$LOG_DIR/05_plan_show.txt" > "$LOG_DIR/05_plan_bedrock_policy.txt" || true
DESTROY="$(terraform show -json day7.tfplan | python3 -c "import json,sys;d=json.load(sys.stdin);print(sum(1 for r in d.get('resource_changes',[]) if set(r['change']['actions'])-{'create','no-op','read'}))")"
case "$PLAN_LINE" in
  "Plan: 36 to add, 0 to change, 0 to destroy.") ;;
  *) die "plan が想定（36 to add, 0 to change, 0 to destroy）と違うので、apply せずに止めます：$PLAN_LINE" ;;
esac
[ "$DESTROY" = "0" ] || die "作成以外の変更があるので止めます。"

step "6. apply して公開 URL を得る"
terraform apply -input=false day7.tfplan 2>&1 | tail -3 | log 06_apply.txt
terraform output 2>&1 | log 06_output.txt
CF_URL="$(terraform output -raw cloudfront_url)"
API="$(terraform output -raw chat_api_endpoint)"
FN="$(terraform output -raw chat_lambda_function_name)"

step "7. ログインせずに API を呼ぶ（401 になるはず）"
curl -s -i -X POST "$API" -H 'Content-Type: application/json' \
  -d '{"message":"hello","conversationHistory":[]}' | head -1 | log 07_curl_401.txt

step "8. 画面で動作を確かめる（人の操作 2）"
cat >&3 <<EOF

>>> 次の URL をブラウザで開いてください（この URL は記録に残しません）：
    $CF_URL
>>> 件名「simplechat: temporary password」のメールの仮パスワードでサインインし、
>>> 新しいパスワード（8 文字以上、英大文字・英小文字・数字を含む）を決めてから、次の質問を送ってください：
    $QUESTION
>>> 回答が表示されたら、ここで Enter を押してください。
EOF
read -r _
sleep 15
aws logs tail "/aws/lambda/$FN" --since 30m \
  --filter-pattern '?"Using model" ?"Bedrock response" ?REPORT ?Switching ?Error' 2>&1 | log 08_lambda_log.txt
terraform state list | log 08_state_list.txt

phase 3 "実装（モデルの切り替えと戻し）と記録（3〜4 分）"
step "9. 実装：モデルを Nova Lite → Nova Micro に変え、同じ質問で比べる"
invoke() {  # $1=ラベル
  aws lambda invoke --function-name "$FN" --cli-binary-format raw-in-base64-out \
    --payload "$(python3 -c "import json;print(json.dumps({'body':json.dumps({'message':'$QUESTION','conversationHistory':[]},ensure_ascii=False)},ensure_ascii=False))")" \
    /tmp/resp.json >/dev/null
  python3 -c "import json;b=json.loads(json.load(open('/tmp/resp.json'))['body']);print('$1', b.get('response') or b)" | log 09_compare.txt
}
invoke "[変更前 nova-lite]"
sed -i -E 's|^model_id = .*|model_id = "us.amazon.nova-micro-v1:0"|' terraform.tfvars
terraform plan -input=false -out=day7.tfplan 2>&1 | tail -3 | log 09_plan_change_tail.txt
terraform show -no-color day7.tfplan | log 09_plan_change_show.txt >/dev/null
CHG="$(terraform show -json day7.tfplan | python3 -c "import json,sys;d=json.load(sys.stdin);print(';'.join(r['address']+':'+'/'.join(r['change']['actions']) for r in d.get('resource_changes',[]) if r['change']['actions']!=['no-op']))")"
echo "変わるリソース：$CHG" | log 09_plan_change_show_summary.txt
[ "$CHG" = "aws_lambda_function.chat:update" ] || die "想定（aws_lambda_function.chat の update だけ）と違うので止めます。"
terraform apply -input=false day7.tfplan 2>&1 | tail -2 | log 09_apply_change.txt
sleep 5
invoke "[変更後 nova-micro]"
sleep 15
aws logs tail "/aws/lambda/$FN" --since 5m \
  --filter-pattern '?"Using model" ?"Bedrock response" ?REPORT ?Error' 2>&1 | log 09_lambda_log.txt

step "10. 戻す（nova-lite に戻して plan・apply）"
sed -i -E 's|^model_id = .*|model_id = "us.amazon.nova-lite-v1:0"|' terraform.tfvars
START=$(date +%s)
terraform plan -input=false -out=day7.tfplan 2>&1 | tail -3 | log 10_plan_revert_tail.txt
terraform apply -input=false day7.tfplan 2>&1 | tail -2 | log 10_apply_revert.txt
echo "戻しにかかった時間：$(( $(date +%s) - START )) 秒" | log 10_apply_revert.txt
terraform plan -input=false -detailed-exitcode >/dev/null 2>&1; echo "戻した後の plan の終了コード（0 なら差分なし）：$?" | log 10_apply_revert.txt

step "11. 記録を commit・push する"
cd "$REPO_ROOT"
if grep -rEl "[0-9]{12}|@[A-Za-z0-9-]+\.[A-Za-z]{2,}|cloudfront\.net" "$LOG_DIR" --include='*.txt' ; then
  die "伏せ字漏れの疑いがあるファイルがあります（~/lec07_run_raw.txt の直前の一覧）。commit せずに止めます。"
fi
git add lectures/07/logs/*.txt
git commit -m "第7回 演習・宿題（基礎・実装）のログ" && git push -u origin lec07
say ""
say "完了しました。Claude に「終わりました」と伝えてください。"
