<script setup>
import { computed, ref } from 'vue'
import BackupTool from './BackupTool.vue'
import PartitionTool from './PartitionTool.vue'
import StackDecoder from './StackDecoder.vue'
import { pick } from '../lib/i18n'

const props = defineProps({
  connected: Boolean,
  lang: { type: String, default: 'zh' },
  chip: { type: String, default: 'ESP32' },
  run: { type: Function, required: true },
  log: { type: Function, required: true },
  logs: { type: Array, default: () => [] }
})

const tr = (pt, en, zh) => pick(props.lang, pt, en, zh)

const tab = ref('backup')
const tabs = computed(() => [
  { id: 'backup', label: tr('Backup / Restaurar', 'Backup / Restore', '备份 / 恢复') },
  { id: 'partitions', label: tr('Partições', 'Partitions', '分区表') },
  { id: 'stack', label: tr('Stack trace', 'Stack trace', '栈回溯') }
])
</script>

<template>
  <div class="tools-view">
    <div class="tools-tabs" role="tablist">
      <button
        v-for="t in tabs"
        :key="t.id"
        type="button"
        role="tab"
        class="src-tab-btn"
        :class="{ active: tab === t.id }"
        :aria-selected="tab === t.id"
        @click="tab = t.id"
      >
        <span>{{ t.label }}</span>
      </button>
    </div>

    <p v-if="!connected && tab !== 'stack'" class="form-hint issue tools-offline">
      {{ tr('Ligue uma placa na página do Programador para usar estas ferramentas.', 'Connect a board on the Programmer page to use these tools.', '请先在烧录器页面连接开发板以使用这些工具。') }}
    </p>

    <BackupTool v-if="tab === 'backup'" :connected="connected" :lang="lang" :chip="chip" :run="run" :log="log" />
    <PartitionTool v-else-if="tab === 'partitions'" :connected="connected" :lang="lang" :chip="chip" :run="run" :log="log" />
    <StackDecoder v-else :lang="lang" :logs="logs" />
  </div>
</template>
