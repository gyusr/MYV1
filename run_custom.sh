#!/usr/bin/env bash
set -euo pipefail # 스크립트 오류 시 즉시 중단

# --- 1. 입력 확인 ---
if [ "$#" -ne 1 ]; then
    echo "오류: 입력 오디오 파일 경로가 필요합니다."
    echo "사용법: $0 /path/to/your/audio.wav"
    exit 1
fi

# --- 2. 기본 변수 설정 ---
INPUT_AUDIO_PATH="$1"
if [ ! -f "$INPUT_AUDIO_PATH" ]; then
    echo "오류: 파일을 찾을 수 없습니다: $INPUT_AUDIO_PATH"
    exit 1
fi

# 프로젝트 루트 디렉터리 (스크립트가 실행되는 위치 기준)
PROJECT_ROOT=$(cd "$(dirname "$0")" && pwd)

# 최종 결과물을 저장할 디렉터리
OUTPUT_DIR="develop_folder"

# 파일 기본 이름 (확장자 제외)
BASENAME=$(basename -- "$INPUT_AUDIO_PATH")
EXPERIMENT_NAME="${BASENAME%.*}_custom_run" # 결과 파일들을 위한 고유 이름

# --- 3. 하이퍼 파라미터 및 설정 ---
# (필요시 이 값들을 수정하세요)
DEVICE="cuda"       # 'cuda' 또는 'cpu'
ALPHA="0.6"         # VAD 퓨전 파라미터 (wav2vec2 가중치)
ONSET="0.55"        # VAD 퓨전 파라미터 (onset 임계값)
OFFSET="0.10"       # VAD 퓨전 파라미터 (offset 임계값)
WHISPER_MODEL="base" # Whisper 모델 (예: tiny, base, small, medium, large)
SPK_EMBEDDER="titanet_large" # 스피커 임베딩 모델

# --- 4. 디렉터리 생성 및 정리 ---
echo "### 0. 출력 디렉터리 생성: $OUTPUT_DIR"
mkdir -p "$PROJECT_ROOT/$OUTPUT_DIR"

echo "### 1. 이전 중간 파일 정리..."
# run_diar_experiment.py가 생성하는 기본 폴더들을 정리
rm -rf "$PROJECT_ROOT/vad_output_frames"
rm -rf "$PROJECT_ROOT/whisper_output_frames"
rm -rf "$PROJECT_ROOT/diarization_output"
rm -f "$PROJECT_ROOT/vad_outs.json" "$PROJECT_ROOT/vad_outs_abs.json"

# --- 5. 메인 파이프라인 실행 (Denoise + VAD + ASR + Diarization) ---
echo "### 2. 메인 파이프라인 실행 중 (Denoise, VAD, ASR, 화자 분리)..."
echo "### 실험 이름: $EXPERIMENT_NAME"

python "$PROJECT_ROOT/scripts/run_diar_experiment.py" \
    --audio-file "$INPUT_AUDIO_PATH" \
    --experiment "$EXPERIMENT_NAME" \
    --device "$DEVICE" \
    --denoise auto \
    --alpha "$ALPHA" \
    --onset "$ONSET" \
    --offset "$OFFSET" \
    --whisper-model "$WHISPER_MODEL" \
    --spk-embedder "$SPK_EMBEDDER"

echo "### 3. 메인 파이프라인 완료. 중간 결과물 확인 중..."

# --- 6. 결과 파일 경로 정의 ---
# run_diar_experiment.py가 생성하는 결과물 경로
PRED_RTTM_PATH="$PROJECT_ROOT/diarization_output/pred_rttms/${EXPERIMENT_NAME}.rttm"
ASR_JSON_PATH="$PROJECT_ROOT/whisper_output_frames/${EXPERIMENT_NAME}.asr.json"
LOG_PATH="$PROJECT_ROOT/logs/neMo_run_${EXPERIMENT_NAME}.log"

# 최종 병합된 텍스트 파일 경로
FINAL_JSONL_PATH="$PROJECT_ROOT/$OUTPUT_DIR/${EXPERIMENT_NAME}_final_transcript.jsonl"

# --- 7. 최종 병합 스크립트 실행 (RTTM + ASR) ---
if [ -f "$PRED_RTTM_PATH" ] && [ -f "$ASR_JSON_PATH" ]; then
    echo "### 4. RTTM(화자)과 ASR(텍스트) 병합 중..."
    python "$PROJECT_ROOT/generate_whisper_speech_labels/merge_rttm_asr.py" \
        --rttm "$PRED_RTTM_PATH" \
        --asr_json "$ASR_JSON_PATH" \
        --out "$FINAL_JSONL_PATH"
else
    echo "오류: RTTM 또는 ASR JSON 파일이 생성되지 않아 병합을 건너뜁니다."
    echo "RTTM 경로: $PRED_RTTM_PATH"
    echo "ASR JSON 경로: $ASR_JSON_PATH"
fi

# --- 8. 모든 결과물을 develop_folder로 이동 ---
echo "### 5. 모든 최종 결과물을 '$OUTPUT_DIR'로 이동..."

if [ -f "$FINAL_JSONL_PATH" ]; then
    echo "  - 최종 병합 텍스트 (jsonl) 저장 완료."
fi
if [ -f "$PRED_RTTM_PATH" ]; then
    mv "$PRED_RTTM_PATH" "$PROJECT_ROOT/$OUTPUT_DIR/"
    echo "  - 화자 분리 (rttm) 파일 이동 완료."
fi
if [ -f "$ASR_JSON_PATH" ]; then
    mv "$ASR_JSON_PATH" "$PROJECT_ROOT/$OUTPUT_DIR/"
    echo "  - 텍스트 변환 (asr.json) 파일 이동 완료."
fi
if [ -f "$LOG_PATH" ]; then
    mv "$LOG_PATH" "$PROJECT_ROOT/$OUTPUT_DIR/"
    echo "  - 실행 로그 (log) 파일 이동 완료."
fi

# --- 9. 임시 파일 정리 ---
echo "### 6. 임시 파일 정리..."
TMP_AUDIO="$PROJECT_ROOT/classbank_audio_data/audio_tmp/${EXPERIMENT_NAME}.wav"
TMP_MANIFEST="$PROJECT_ROOT/manifests/tmp_${EXPERIMENT_NAME}.jsonl"
if [ -f "$TMP_AUDIO" ]; then
    rm -f "$TMP_AUDIO"
fi
if [ -f "$TMP_MANIFEST" ]; then
    rm -f "$TMP_MANIFEST"
fi

echo "---"
echo "✅ 모든 작업 완료. 최종 결과물이 '$OUTPUT_DIR' 폴더에 저장되었습니다."
