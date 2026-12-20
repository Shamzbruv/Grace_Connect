// Validate the ISO base media movie clock, independent of the browser.
export function movieDuration(input: ArrayBuffer): number {
  const v = new DataView(input);
  const code = (offset:number) => String.fromCharCode(...new Uint8Array(input,offset,4));
  function find(start:number,end:number,type:string) {
    for (let i=start; i+8<=end;) {
      let size = v.getUint32(i);
      let header = 8;
      if (size===1 && i+16<=end) { size=Number(v.getBigUint64(i+8)); header=16; }
      if (size===0) size=end-i;
      if (size<header || i+size>end) break;
      if (code(i+4)===type) return [i+header,i+size];
      i+=size;
    }
    throw Error("Invalid MP4");
  }
  if (input.byteLength<32 || code(4)!=="ftyp") throw Error("Invalid format");
  find(0,input.byteLength,"mdat");
  const [a,b]=find(0,input.byteLength,"moov");
  find(a,b,"trak");
  const [offset,limit]=find(a,b,"mvhd");
  const version=v.getUint8(offset);
  const base=offset+(version===1?20:12);
  if(version>1 || base+(version===1?12:8)>limit) throw Error("Invalid header");
  const clock=v.getUint32(base);
  const ticks=version===1?Number(v.getBigUint64(base+4)):v.getUint32(base+4);
  const ms=Math.ceil(ticks*1000/clock);
  if (!Number.isFinite(ms) || ms<500 || ms>60000) throw Error("Invalid duration");
  return ms;
}