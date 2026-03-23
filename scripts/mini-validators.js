const web3 = require('web3')
const RLP = require('rlp');

// Configure
const miniValidators = [
  "0x05af951F0cbF12a349d2DE54107D0cfBfeDB4226",
  "0x573B5cD05E645095002c64532558F03AA74e6961",
  "0xf8837F9953a2853425962411b6e6408839E7a009",
];

const miniValidatorSetBytes = web3.utils.bytesToHex(RLP.encode(miniValidators));
// console.log(miniValidatorSetBytes);

exports = module.exports = {
  miniValidatorSetBytes,
};
