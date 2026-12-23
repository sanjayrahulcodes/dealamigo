(function(root,factory){if(typeof module==="object"&&module.exports)module.exports=factory();else root.DealDemo=factory()})(typeof globalThis!=="undefined"?globalThis:this,function(){
"use strict";
const products=Object.freeze([
{id:"notebooks",name:"200-page notebook",supplier:"Paperworks Supply",price:6000,discount:15,moq:10,stock:500},
{id:"bolts",name:"M8 hex bolt",supplier:"Workshop Supply",price:1200,discount:18,moq:50,stock:4000},
{id:"bulbs",name:"9W LED bulb",supplier:"Lightworks Supply",price:5500,discount:20,moq:25,stock:1200}
]);
function start(id,quantity){const p=products.find(x=>x.id===id);if(!p||!Number.isSafeInteger(quantity)||quantity<1||quantity>p.stock)throw Error("Choose a valid quantity within stock.");return {p,quantity,floor:Math.ceil(p.price*(100-p.discount)/100),offer:p.price,asks:0,status:"negotiating",pending:null,reason:null,final:null};}
function open(s){if(s.status!=="negotiating")throw Error("Start a new negotiation or resolve the current request.");}
function propose(s,rate){open(s);if(!Number.isSafeInteger(rate)||rate<1||rate>s.p.price)throw Error("Enter a proposed rate between zero and list price.");const x={...s,asks:s.asks+1};if(rate<s.floor)return {...x,status:"pending",pending:rate,reason:"Requested rate is below the automatic price floor."};if(x.quantity<x.p.moq)return {...x,status:"pending",pending:rate,reason:"Order is below the supplier's minimum quantity."};if(x.quantity*rate>1500000)return {...x,status:"pending",pending:rate,reason:"Order exceeds the owner approval threshold."};if(x.asks<=2)return x;const step=Math.floor((x.p.price-x.floor)*Math.min((x.asks-2)/4,1));return {...x,offer:Math.max(rate,x.floor,x.p.price-step)};}
function accept(s){open(s);if(s.quantity<s.p.moq||s.quantity*s.offer>1500000)return {...s,status:"pending",pending:s.offer,reason:s.quantity<s.p.moq?"Order is below the supplier's minimum quantity.":"Order exceeds the owner approval threshold."};return {...s,status:"closed",final:s.offer};}
function decide(s,approved){if(s.status!=="pending")throw Error("No pending request.");return approved?{...s,status:"closed",final:s.pending,pending:null}:{...s,status:"negotiating",offer:Math.max(s.floor,s.offer),pending:null,reason:null};}
return {products,start,propose,accept,decide};
});
