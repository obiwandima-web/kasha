// Tenths of a second of mono 16-bit sound.
registerProcessor('copy', class extends AudioWorkletProcessor {
  size = Math.round(sampleRate / 10); part = new Int16Array(this.size); n = 0;
  process([input]) {
    if (!input.length) return true;
    for (let i = 0; i < input[0].length; i++) {
      let v = 0; for (const c of input) v += c[i]; v = Math.max(-1, Math.min(1, v / input.length));
      this.part[this.n++] = v * 32767;
      if (this.n === this.size) { this.port.postMessage(this.part.buffer, [this.part.buffer]); this.part = new Int16Array(this.size); this.n = 0; }
    }
    return true;
  }
});
