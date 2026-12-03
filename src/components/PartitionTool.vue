<script setup>
import { computed, ref } from 'vue'
import { md5 } from '../lib/md5'
import { binaryStringToBytes, bytesToBinaryString, flashSizeLabel } from '../lib/flashimage'
import { downloadBytes, formatBytes, readFileBytes } from '../lib/files'
import { readFlashChunked } from '../lib/loader'
import { pick } from '../lib/i18n'
import {
  PRESETS, TABLE_OFFSET, TABLE_SIZE, buildTable, parseCsv, parseTable, subtypeName, toCsv, typeLabel, validateTable
} from '../lib/partitions'

const props = defineProps({
  connected: Boolean,
  lang: { type: String, default: 'zh' },
  chip: { type: String, default: 'ESP32' },
  run: { type: Function, required: true },
  log: { type: Function, required: true }
})

const tr = (pt, en, zh) => pick(props.lang, pt, en, zh)
const csvText = ref(PRESETS['ota-4mb'])
const flashBytes = ref(0)
const busy = ref(false)
const progress = ref(0)
const status = ref('')
const confirmWrite = ref(false)
const targetName = ref('')
const imageFile = ref(null)
const unsupported = computed(() => props.chip === 'ESP8266')

const parsed = computed(() => {
  try {
    const entries = parseCsv(csvText.value)
    return { entries, error: '', problems: validateTable(entries, flashBytes.value) }
  } catch (err) {
    return { entries: [], error: err.message, problems: [] }
  }
})

const canWrite = computed(() => !parsed.value.error && !parsed.value.problems.length && parsed.value.entries.length > 0)
const target = computed(() => parsed.value.entries.find(e => e.name === targetName.value) || null)

const hex = (n) => `0x${n.toString(16)}`

function setProgress(pct, text) {
  progress.value = pct
  status.value = text
}

async function task(label, fn) {
  busy.value = true
  setProgress(0, tr('A ligar ao bootloader...', 'Connecting to bootloader...', '正在连接 bootloader...'))
  const ok = await props.run(fn)
  status.value = ok ? `${label} ✓` : `${label} ✗`
  busy.value = false
  return ok
}

async function readTable() {
  await task(tr('Leitura da tabela', 'Read table', '读取分区表'), async (loader) => {
    const kb = await loader.getFlashSize().catch(() => 0)
    if (kb) flashBytes.value = kb * 1024
    const bytes = await loader.readFlash(TABLE_OFFSET, TABLE_SIZE)
    const { entries, md5Ok } = parseTable(bytes)
    if (!entries.length) throw new Error(tr('Não foi encontrada nenhuma tabela de partições em 0x8000.', 'No partition table found at 0x8000.', '在 0x8000 处未找到分区表。'))
    csvText.value = toCsv(entries)
    targetName.value = entries[0].name
    props.log(tr(
      `✓ Tabela lida: ${entries.length} partições${md5Ok === false ? ' (atenção: o MD5 da tabela não confere)' : ''}${kb ? `, flash de ${flashSizeLabel(kb)}` : ''}.`,
      `✓ Table read: ${entries.length} partitions${md5Ok === false ? ' (warning: table MD5 mismatch)' : ''}${kb ? `, ${flashSizeLabel(kb)} flash` : ''}.`,
      `✓ 已读取分区表：${entries.length} 个分区${md5Ok === false ? '（警告：分区表 MD5 不匹配）' : ''}${kb ? `，Flash ${flashSizeLabel(kb)}` : ''}。`
    ), 'success')
  })
}

async function writeTable() {
  if (!canWrite.value || !confirmWrite.value) return
  const bytes = buildTable(parsed.value.entries)
  await task(tr('Gravação da tabela', 'Write table', '写入分区表'), async (loader) => {
    await loader.writeFlash({
      fileArray: [{ data: bytesToBinaryString(bytes), address: TABLE_OFFSET }],
      flashMode: 'keep', flashFreq: 'keep', flashSize: 'keep', eraseAll: false, compress: true,
      calculateMD5Hash: (image) => md5(binaryStringToBytes(image)),
      reportProgress: (_i, written, total) => setProgress(Math.round((written / total) * 100), `${Math.round((written / total) * 100)}%`)
    })
    props.log(tr(`✓ Tabela de partições gravada em ${hex(TABLE_OFFSET)} (${parsed.value.entries.length} partições).`, `✓ Partition table written at ${hex(TABLE_OFFSET)} (${parsed.value.entries.length} partitions).`, `✓ 分区表已写入 ${hex(TABLE_OFFSET)}（${parsed.value.entries.length} 个分区）。`), 'success')
  })
  confirmWrite.value = false
}

function downloadTable() {
  downloadBytes(buildTable(parsed.value.entries), 'partition-table.bin')
}

function downloadCsv() {
  downloadBytes(new TextEncoder().encode(csvText.value), 'partitions.csv', 'text/csv')
}

async function onTableFile(event) {
  const file = event.target.files?.[0]
  event.target.value = ''
  if (!file) return
  const bytes = await readFileBytes(file)
  if (bytes[0] === 0xaa && bytes[1] === 0x50) {
    csvText.value = toCsv(parseTable(bytes).entries)
  } else {
    csvText.value = new TextDecoder().decode(bytes)
  }
}

function onImageFile(event) {
  imageFile.value = event.target.files?.[0] || null
  event.target.value = ''
}

const imageProblem = computed(() => {
  if (!target.value || !imageFile.value) return ''
  if (imageFile.value.size > target.value.size) {
    return tr(
      `A imagem (${formatBytes(imageFile.value.size)}) não cabe na partição ${target.value.name} (${formatBytes(target.value.size)}).`,
      `The image (${formatBytes(imageFile.value.size)}) does not fit in ${target.value.name} (${formatBytes(target.value.size)}).`,
      `镜像（${formatBytes(imageFile.value.size)}）超出了分区 ${target.value.name}（${formatBytes(target.value.size)}）的容量。`
    )
  }
  return ''
})

async function writeImage() {
  if (!target.value || !imageFile.value || imageProblem.value) return
  const part = target.value
  const bytes = await readFileBytes(imageFile.value)
  await task(tr('Gravação da imagem', 'Write image', '写入镜像'), async (loader) => {
    props.log(tr(`A gravar ${imageFile.value.name} em ${part.name} (${hex(part.offset)})...`, `Writing ${imageFile.value.name} to ${part.name} (${hex(part.offset)})...`, `正在写入 ${imageFile.value.name} 到 ${part.name}（${hex(part.offset)}）...`), 'system')
    await loader.writeFlash({
      fileArray: [{ data: bytesToBinaryString(bytes), address: part.offset }],
      flashMode: 'keep', flashFreq: 'keep', flashSize: 'keep', eraseAll: false, compress: true,
      calculateMD5Hash: (image) => md5(binaryStringToBytes(image)),
      reportProgress: (_i, written, total) => setProgress(Math.round((written / total) * 100), `${Math.round((written / total) * 100)}%`)
    })
    props.log(tr(`✓ Imagem gravada em ${part.name} e verificada (MD5).`, `✓ Image written to ${part.name} and verified (MD5).`, `✓ 镜像已写入 ${part.name} 并通过 MD5 校验。`), 'success')
  })
}

async function readPartition() {
  if (!target.value) return
  const part = target.value
  await task(tr('Leitura da partição', 'Read partition', '读取分区'), async (loader) => {
    const data = await readFlashChunked(loader, part.offset, part.size, (done, total) => {
      setProgress(Math.round((done / total) * 100), `${formatBytes(done)} / ${formatBytes(total)}`)
    })
    downloadBytes(data, `${part.name}-${hex(part.offset)}.bin`)
    props.log(tr(`✓ Partição ${part.name} guardada (${formatBytes(part.size)}, MD5 ${md5(data)}).`, `✓ Partition ${part.name} saved (${formatBytes(part.size)}, MD5 ${md5(data)}).`, `✓ 分区 ${part.name} 已保存（${formatBytes(part.size)}，MD5 ${md5(data)}）。`), 'success')
  })
}
</script>

<template>
  <div class="tool-grid">
    <p v-if="unsupported" class="form-hint issue tool-panel wide">
      {{ tr('O ESP8266 não usa tabela de partições ESP-IDF.', 'The ESP8266 does not use an ESP-IDF partition table.', 'ESP8266 不使用 ESP-IDF 分区表。') }}
    </p>

    <section class="tool-panel wide">
      <h3>{{ tr('Tabela de partições', 'Partition table', '分区表') }}</h3>
      <p class="form-hint">{{ tr('Leia a tabela da placa, edite o CSV (formato ESP-IDF) e grave-a em 0x8000. Se mudar offsets de partições que já têm dados, a aplicação deixa de arrancar até ser regravada.', 'Read the table from the board, edit the CSV (ESP-IDF format) and write it at 0x8000. Moving partitions that already hold data will break the boot until they are rewritten.', '从开发板读取分区表，编辑 CSV（ESP-IDF 格式）并写入 0x8000。移动已存有数据的分区会导致无法启动，直到重新写入为止。') }}</p>
      <div class="tool-actions">
        <button class="tool-btn" :disabled="!connected || busy || unsupported" @click="readTable">{{ tr('Ler da placa', 'Read from board', '从开发板读取') }}</button>
        <label class="tool-btn">
          {{ tr('Abrir .csv / .bin', 'Open .csv / .bin', '打开 .csv / .bin') }}
          <input type="file" accept=".csv,.bin,.txt" hidden @change="onTableFile" />
        </label>
        <select class="plotter-select" @change="csvText = PRESETS[$event.target.value]; $event.target.selectedIndex = 0" :aria-label="tr('Modelos', 'Presets', '预设')">
          <option value="">{{ tr('Modelos…', 'Presets…', '预设…') }}</option>
          <option value="ota-4mb">{{ tr('OTA 4 MB', 'OTA 4 MB', 'OTA 4 MB') }}</option>
          <option value="noota-4mb">{{ tr('Sem OTA 4 MB', 'No OTA 4 MB', '无 OTA 4 MB') }}</option>
          <option value="ota-8mb">OTA 8 MB</option>
          <option value="ota-16mb">OTA 16 MB</option>
        </select>
        <button class="tool-btn" :disabled="!canWrite" @click="downloadTable">.bin</button>
        <button class="tool-btn" @click="downloadCsv">.csv</button>
      </div>

      <textarea v-model="csvText" class="csv-editor mono-font" rows="9" spellcheck="false"></textarea>

      <p v-if="parsed.error" class="form-hint issue">{{ parsed.error }}</p>
      <p v-for="problem in parsed.problems" :key="problem" class="form-hint issue">{{ problem }}</p>

      <table v-if="parsed.entries.length" class="tool-table">
        <thead>
          <tr><th>{{ tr('Nome', 'Name', '名称') }}</th><th>{{ tr('Tipo', 'Type', '类型') }}</th><th>{{ tr('Subtipo', 'SubType', '子类型') }}</th><th>{{ tr('Offset', 'Offset', '偏移') }}</th><th>{{ tr('Tamanho', 'Size', '大小') }}</th></tr>
        </thead>
        <tbody>
          <tr v-for="e in parsed.entries" :key="e.name">
            <td class="mono">{{ e.name }}</td>
            <td>{{ typeLabel(e.type) }}</td>
            <td>{{ subtypeName(e.type, e.subtype) }}</td>
            <td class="mono">{{ hex(e.offset) }}</td>
            <td class="mono">{{ formatBytes(e.size) }}</td>
          </tr>
        </tbody>
      </table>

      <label class="check-row">
        <input type="checkbox" v-model="confirmWrite" :disabled="!canWrite || busy" />
        <span>{{ tr('Compreendo que a tabela atual da placa será substituída', 'I understand the board partition table will be replaced', '我了解开发板当前分区表将被替换') }}</span>
      </label>
      <button class="btn-erase-flash" :disabled="!connected || busy || unsupported || !canWrite || !confirmWrite" @click="writeTable">
        <span v-if="busy" class="spinner"></span>
        <span>{{ tr('Gravar tabela na placa', 'Write table to board', '写入分区表到开发板') }}</span>
      </button>
    </section>

    <section class="tool-panel wide">
      <h3>{{ tr('Imagem de partição (NVS, SPIFFS, LittleFS, FAT…)', 'Partition image (NVS, SPIFFS, LittleFS, FAT…)', '分区镜像（NVS、SPIFFS、LittleFS、FAT…）') }}</h3>
      <p class="form-hint">{{ tr('Grava uma imagem já construída (por exemplo com mkspiffs, mklittlefs ou nvs_partition_gen) no início de uma partição da tabela acima, ou descarrega o conteúdo atual da partição.', 'Writes a prebuilt image (e.g. from mkspiffs, mklittlefs or nvs_partition_gen) to the start of a partition from the table above, or downloads the current partition contents.', '将已构建的镜像（例如通过 mkspiffs、mklittlefs 或 nvs_partition_gen 生成）写入上表某分区的起始位置，或下载分区的当前内容。') }}</p>
      <label class="mini-field">
        <span>{{ tr('Partição', 'Partition', '分区') }}</span>
        <select v-model="targetName" class="custom-select">
          <option value="" disabled>—</option>
          <option v-for="e in parsed.entries" :key="e.name" :value="e.name">{{ e.name }} · {{ hex(e.offset) }} · {{ formatBytes(e.size) }}</option>
        </select>
      </label>
      <label class="file-pick">
        <input type="file" accept=".bin" @change="onImageFile" :disabled="busy" />
        <span>{{ imageFile ? `${imageFile.name} · ${formatBytes(imageFile.size)}` : tr('Escolher imagem .bin', 'Choose .bin image', '选择 .bin 镜像') }}</span>
      </label>
      <p v-if="imageProblem" class="form-hint issue">{{ imageProblem }}</p>
      <div class="tool-actions">
        <button class="btn-flash" :disabled="!connected || busy || !target || !imageFile || !!imageProblem" @click="writeImage">{{ tr('Gravar imagem na partição', 'Write image to partition', '写入镜像到分区') }}</button>
        <button class="tool-btn" :disabled="!connected || busy || !target" @click="readPartition">{{ tr('Descarregar partição', 'Download partition', '下载分区') }}</button>
      </div>
    </section>

    <div v-if="busy || progress > 0" class="progress-container tool-progress">
      <div class="progress-bar-wrap">
        <div class="progress-bar-fill" :style="{ width: `${progress}%` }"></div>
      </div>
      <div class="progress-meta">
        <span class="progress-status">{{ status }}</span>
        <span class="progress-percent">{{ progress }}%</span>
      </div>
    </div>
  </div>
</template>
