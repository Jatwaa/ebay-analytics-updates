export function summarize(prices, buckets = 10) {
  if (!prices || prices.length === 0) return { count: 0, min: null, max: null, avg: null, median: null, p25: null, p75: null, histogram: [] };
  const sorted = prices.slice().sort((a,b)=>a-b);
  const min = sorted[0]; const max = sorted[sorted.length-1];
  const avg = sorted.reduce((s,v)=>s+v,0)/sorted.length;
  const median = percentile(sorted,0.5);
  const p25 = percentile(sorted,0.25);
  const p75 = percentile(sorted,0.75);
  const step = ((max-min)/buckets)>0?((max-min)/buckets):1;
  const histogram = Array.from({length:buckets},(_,i)=>{
    const start=min+i*step, end=start+step;
    const count=sorted.filter(v=>v>=start && (i===buckets-1 || v<end)).length;
    return [start,count];
  });
  return { count: sorted.length, min, max, avg, median, p25, p75, histogram };
}
function percentile(sorted,p){ if(sorted.length===0) return null; const idx=Math.min(Math.max(p*(sorted.length-1),0),sorted.length-1); const lo=Math.floor(idx), hi=Math.ceil(idx); return lo===hi?sorted[lo]:sorted[lo]+(idx-lo)*(sorted[hi]-sorted[lo]); }
