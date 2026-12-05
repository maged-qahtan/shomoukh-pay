import {inflateRawSync} from 'node:zlib';
// Strict demo ZIP subset: reject descriptors, encryption, ZIP64, extra entries and external links.
function preflight(b){
 const end=b.length-22;if(end<0||b.readUInt32LE(end)!==0x06054b50||b.readUInt16LE(end+20)!==0||b.readUInt32LE(end+4)!==0)throw Error('invalid zip');
 const count=b.readUInt16LE(end+10),start=b.readUInt32LE(end+16);if(count<1||count>32||b.readUInt16LE(end+8)!==count||start+b.readUInt32LE(end+12)!==end)throw Error('invalid directory');
 let pos=start,total=0;const names=new Set(),ranges=[];
 for(let i=0;i<count;i++){
 if(pos+46>end||b.readUInt32LE(pos)!==0x02014b50)throw Error('invalid entry');
 const flags=b.readUInt16LE(pos+8),method=b.readUInt16LE(pos+10),compressed=b.readUInt32LE(pos+20),size=b.readUInt32LE(pos+24),nl=b.readUInt16LE(pos+28),extra=b.readUInt16LE(pos+30),comment=b.readUInt16LE(pos+32),off=b.readUInt32LE(pos+42);
 if(pos+46+nl+extra+comment>end||flags&~0x800||![0,8].includes(method)||size>524288||(total+=size)>2097152||off+30>start)throw Error('unsafe entry');
 const name=b.toString('utf8',pos+46,pos+46+nl);if(names.has(name)||!(/^(?:\[Content_Types\]\.xml|_rels\/\.rels|docProps\/(?:app|core)\.xml|xl\/(?:workbook\.xml|styles\.xml|sharedStrings\.xml|theme\/theme1\.xml|_rels\/workbook\.xml\.rels|worksheets\/sheet1\.xml))$/.test(name)))throw Error('unsupported part');names.add(name);
 if(b.readUInt32LE(off)!==0x04034b50||b.readUInt16LE(off+6)!==flags||b.readUInt16LE(off+8)!==method||b.readUInt32LE(off+18)!==compressed||b.readUInt32LE(off+22)!==size||b.readUInt16LE(off+26)!==nl||b.toString('utf8',off+30,off+30+nl)!==name)throw Error('inconsistent entry');
 const data=off+30+nl+b.readUInt16LE(off+28),finish=data+compressed;if(finish>start||ranges.some(([a,z])=>off<z&&finish>a))throw Error('overlap');ranges.push([off,finish]);
 const raw=method===0?b.subarray(data,finish):inflateRawSync(b.subarray(data,finish),{maxOutputLength:Math.max(1,size)});if(raw.length!==size)throw Error('invalid size');
 const xml=new TextDecoder('utf-8',{fatal:true}).decode(raw);if(xml.includes('\u0000')||/<!DOCTYPE|<!ENTITY|<\s*(?:[\w.-]+:)?f(?:\s|\/|>)|TargetMode\s*=\s*["']External["']/i.test(xml))throw Error('unsafe XML');
 pos+=46+nl+extra+comment;
 }if(pos!==end)throw Error('invalid directory');
}
import readXlsxFile from 'read-excel-file/node';
export async function readSyntheticWorkbook(buffer){
 if(!Buffer.isBuffer(buffer)||buffer.length>262144||buffer[0]!==80||buffer[1]!==75)throw Error('invalid workbook');
 preflight(buffer);
 const rows=await readXlsxFile(buffer);
 if(rows.length<2||rows.length>101||rows[0].length!==1||rows[0][0]!=='code')throw Error('invalid header');
 return rows.slice(1).map(r=>{if(r.length!==1||typeof r[0]!=='string'||!/^TEST-[A-Z0-9-]{1,64}$/.test(r[0]))throw Error('synthetic codes only');return r[0]});
}
