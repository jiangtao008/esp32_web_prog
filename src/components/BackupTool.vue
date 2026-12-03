<script setup>
import { computed, ref } from 'vue'
import { md5 } from '../lib/md5'
import { binaryStringToBytes, bytesToBinaryString, flashSizeLabel, flashSizeToBytes } from '../lib/flashimage'
import { downloadBytes, formatBytes, readFileBytes } from '../lib/files'
import { readFlashChunked } from '../lib/loader'
import { pick } from '../lib/i18n'

const props = defineProps({
  connected: Boolean,
  lang: { type: String, default: 'zh' },
  chip: { type: String, default: 'ESP32' },
  run: { type: Function, required: true },
  log: { type: Function, required: true }
})

const tr = (pt, en, zh) => pick(props.lang, pt, en, zh)
const SIZES = ['auto', '1MB', '2MB', '4MB', '8MB', '16MB']

const sizeChoice = ref('auto')
const busy = ref(false)
const progress = ref(0)
const status = ref('')
const restoreFile = ref(null)
const confirmRestore = ref(false)

async function resolveSize(loader) {
  if (sizeChoice.value !== 'auto') return flashSizeToBytes(sizeChoice.value)
  const kb = await loader.getFlashSize().catch(() => 0)
  if (!kb) throw new Error(tr('Não foi possível detetar o tamanho da flash. Escolha-o manualmente.', 'Could not detect the flash size. Pick it manually.', '无法检测 Flash 大小，请手动选择。'))
  props.log(tr(`Tamanho da flash detetado: ${flashSizeLabel(kb)}`, `Detected flash size: ${flashSizeLabel(kb)}`, `检测到的 Flash 大小：${flashSizeLabel(kb)}`), 'system')
  return kb * 1024
}

async function backup() {
  busy.value = true
  progress.value = 0
  status.value = tr('A ligar ao bootloader...', 'Connecting to bootloader...', '正在连接 bootloader...')
  const ok = await props.run(async (loader) => {
    const total = await resolveSize(loader)
    props.log(tr(`A ler ${formatBytes(total)} da flash...`, `Reading ${formatBytes(total)} from flash...`, `正在读取 Flash 中的 ${formatBytes(total)}...`), 'system')
    const image = await readFlashChunked(loader, 0, total, (done) => {
      progress.value = Math.round((done / total) * 100)
      status.value = `${tr('A ler', 'Reading', '读取中')}: ${progress.value}% (${formatBytes(done)} / ${formatBytes(total)})`
    })
    const name = `esp-backup-${props.chip.toLowerCase()}-${flashSizeLabel(total / 1024)}-${new Date().toISOString().slice(0, 10)}.bin`
    downloadBytes(image, name)
    props.log(tr(`✓ Backup guardado: ${name} (MD5 ${md5(image)})`, `✓ Backup saved: ${name} (MD5 ${md5(image)})`, `✓ 备份已保存：${name}（MD5 ${md5(image)}）`), 'success')
  })
  status.value = ok ? tr('Backup concluído.', 'Backup complete.', '备份完成。') : tr('Backup falhou.', 'Backup failed.', '备份失败。')
  busy.value = false
}

function onRestoreFile(event) {
  restoreFile.value = event.target.files?.[0] || null
  confirmRestore.value = false
  event.target.value = ''
}

async function restore() {
  if (!restoreFile.value || !confirmRestore.value) return
  busy.value = true
  progress.value = 0
  status.value = tr('A ligar ao bootloader...', 'Connecting to bootloader...', '正在连接 bootloader...')
  const data = await readFileBytes(restoreFile.value)
  const ok = await props.run(async (loader) => {
    const flashBytes = await resolveSize(loader).catch(() => 0)
    if (flashBytes && data.length > flashBytes) {
      throw new Error(tr('A imagem é maior do que a flash da placa.', 'The image is larger than the board flash.', '镜像大于开发板 Flash 容量。'))
    }
    props.log(tr(`A restaurar ${restoreFile.value.name} (${formatBytes(data.length)}) em 0x0...`, `Restoring ${restoreFile.value.name} (${formatBytes(data.length)}) at 0x0...`, `正在恢复 ${restoreFile.value.name}（${formatBytes(data.length)}）到 0x0...`), 'system')
    await loader.writeFlash({
      fileArray: [{ data: bytesToBinaryString(data), address: 0 }],
      flashMode: 'keep',
      flashFreq: 'keep',
      flashSize: 'keep',
      eraseAll: true,
      compress: true,
      calculateMD5Hash: (image) => md5(binaryStringToBytes(image)),
      reportProgress: (_i, written, total) => {
        progress.value = Math.round((written / total) * 100)
        status.value = `${tr('A restaurar', 'Restoring', '恢复中')}: ${progress.value}%`
      }
    })
    props.log(tr('✓ Imagem restaurada e verificada (MD5).', '✓ Image restored and verified (MD5).', '✓ 镜像已恢复并通过 MD5 校验。'), 'success')
  })
  status.value = ok ? tr('Restauro concluído.', 'Restore complete.', '恢复完成。') : tr('Restauro falhou.', 'Restore failed.', '恢复失败。')
  confirmRestore.value = false
  busy.value = false
}
</script>

<template>
  <div class="tool-grid">
    <section class="tool-panel">
      <h3>{{ tr('Criar backup da flash', 'Back up the flash', '备份 Flash') }}</h3>
      <p class="form-hint">{{ tr('Lê toda a flash da placa e guarda-a num ficheiro .bin que pode ser restaurado mais tarde. Use 921600 baud para ser mais rápido.', 'Reads the whole flash and saves it as a .bin file you can restore later. Use 921600 baud for speed.', '读取整块 Flash 并保存为 .bin 文件，之后可恢复。使用 921600 波特率可加快速度。') }}</p>
      <label class="mini-field">
        <span>{{ tr('Tamanho a ler', 'Size to read', '读取大小') }}</span>
        <select v-model="sizeChoice" class="custom-select" :disabled="busy">
          <option v-for="o in SIZES" :key="o" :value="o">{{ o === 'auto' ? tr('Detetar automaticamente', 'Auto-detect', '自动检测') : o }}</option>
        </select>
      </label>
      <button class="btn-flash" :disabled="!connected || busy" @click="backup">
        <span v-if="busy" class="spinner"></span>
        <span>{{ tr('Descarregar backup', 'Download backup', '下载备份') }}</span>
      </button>
    </section>

    <section class="tool-panel">
      <h3>{{ tr('Restaurar imagem completa', 'Restore a full image', '恢复完整镜像') }}</h3>
      <p class="form-hint">{{ tr('Apaga a flash e grava a imagem em 0x0. Use ficheiros criados pelo backup desta ferramenta (ou por "esptool read_flash").', 'Erases the flash and writes the image at 0x0. Use files made by this backup (or by "esptool read_flash").', '擦除 Flash 并将镜像写入 0x0。请使用本工具备份（或 esptool read_flash）生成的镜像文件。') }}</p>
      <label class="file-pick">
        <input type="file" accept=".bin" @change="onRestoreFile" :disabled="busy" />
        <span>{{ restoreFile ? `${restoreFile.name} · ${formatBytes(restoreFile.size)}` : tr('Escolher ficheiro .bin', 'Choose .bin file', '选择 .bin 文件') }}</span>
      </label>
      <label class="check-row">
        <input type="checkbox" v-model="confirmRestore" :disabled="!restoreFile || busy" />
        <span>{{ tr('Compreendo que todo o conteúdo atual da flash será substituído', 'I understand the current flash contents will be replaced', '我了解当前 Flash 的全部内容将被替换') }}</span>
      </label>
      <button class="btn-erase-flash" :disabled="!connected || busy || !restoreFile || !confirmRestore" @click="restore">
        <span v-if="busy" class="spinner"></span>
        <span>{{ tr('Restaurar imagem', 'Restore image', '恢复镜像') }}</span>
      </button>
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
