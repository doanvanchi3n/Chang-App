import assert from 'node:assert/strict';
import { ollamaReply } from '../../supabase/functions/study-assistant/ollama.mjs';

// Explicit opt-in smoke test: real Ollama, no Supabase calls or business writes.
const today=new Date(Date.now()+7*3600000).toISOString().slice(0,10);
const firstText='Từ 20:10 đến 21:10, ôn TOEIC 20 phút, nghỉ 10 phút, đọc tài liệu 30 phút';
const start=Date.now();
const first=await ollamaReply({today,history:[{role:'user',content:firstText}]});
console.log('Lượt đầu:',JSON.stringify(first));
assert.equal(first.planning_intent.start_minute,1210);assert.equal(first.planning_intent.end_minute,1270);
assert.equal(first.planning_intent.total_minutes,60);assert.equal(first.planning_intent.tasks.length,2);
const second=await ollamaReply({today,previous:first.planning_intent,history:[{role:'user',content:firstText},{role:'assistant',content:first.reply},{role:'user',content:'Chỉ sửa thời lượng TOEIC thành 30 phút, giữ nguyên các mục còn lại.'}]});
assert.equal(second.planning_intent.total_minutes,70);assert.equal(second.planning_intent.excess_minutes,10);
assert.equal(second.planning_intent.break_minutes,10);assert.equal(second.planning_intent.tasks[1].minutes,30);
assert.equal(second.planning_intent.tasks[0].task_id,first.planning_intent.tasks[0].task_id);
assert.equal(second.planning_intent.start_minute,1210);assert.equal(second.planning_intent.end_minute,1270);
console.log(JSON.stringify({model:'qwen3:1.7b',think:false,first:first.planning_intent,edited:second.planning_intent,elapsed_seconds:Math.round((Date.now()-start)/1000)},null,2));
