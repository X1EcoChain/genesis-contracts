## Genesis generation

Before generating the genesis file, initial validator set and initial balance holders must be defined.

1. Generate the initial validators key set: operator, consensus and vote keys:
```bash
# set separate DATADIR for each validator
export DATADIR="./node0"
# create password file with at least 10 characters
echo "mysecretpassword" > pass
# generate consensus account
./geth account new --password pass --datadir ${DATADIR}
# generate operator account
./geth account new --password pass --datadir ${DATADIR}
# generate bls keys
./geth bls wallet create --blspassword ./pass --datadir ${DATADIR}
./geth bls account new --blspassword ./pass --datadir ${DATADIR}
# Lookup account addresses
./geth account list --datadir ${DATADIR}
# Lookup vote public key
./geth bls account list --blspassword pass --datadir ${DATADIR}
```
2. Generate the initial holder address using any familiar method
```bash
# using geth
./geth account new --password pass --datadir ${DATADIR}
# using cast
cast wallet new-mnemonic
```
3. Modify the `scripts/validators.js` file and fill in the initial validators to the `validators` array there. Set all addresses to consensus address, since fee one are not used after fusion upgrades. Set vote public keys in the `bLSPublicKeys` array in the same order as `validators`.
```js
const validators = [
  {
    consensusAddr: '<consensus_address>',
    feeAddr: '<consensus_address>',
    bscFeeAddr: '<consensus_address>',
    votingPower: 0x000001d1a94a2000,
  },
];
const bLSPublicKeys = [
  '<vote_public_key>',
];
```
4. Modify the `scripts/init_holders.js` to set the native currency balance owners in the `init_holders` array.
```js
const init_holders = [
  {
     address: '<init_holder_address>',
     balance: BigInt('<balance>').toString(16) // in wei
  },
  {
     address: 'init_holder_address_2',
     balance: BigInt('<balance_2>').toString(16) // in wei
  },{
     address: '<validator_1_operator_address>',
     balance: BigInt('<balance_for_stake>').toString(16) // at least minSelfDelegationBNB (2001 ether in wei)
  },{
     address: '<validator_2_operator_address>',
     balance: BigInt('<balance_for_stake>').toString(16)
  },
  ...
];
```
5. Run the genesis generation script, set INIT_OWNER_ADDRESS to the desired address (one of init holders or any other address you have the keys for). Change parameters values for the particular network.
```bash
    poetry run python -m scripts.generate dev \
      --dev-chain-id 716 \
      --epoch 400 \
      --breathe-block-interval 1200 \
      --block-interval 3 \
      --stake-hub-protector "0x<init_owner_address>" \
      --owner-address "0x<init_owner_address>" \
      --governor-protector "0x<init_owner_address>" \
      --unbond-period "1 days" \
      --downtime-jail-time "10 minutes" \
      --felony-jail-time "1 days" \
      --misdemeanor-threshold "50" \
      --felony-threshold "150" \
      --init-voting-delay "1 minutes / BLOCK_INTERVAL" \
      --init-voting-period "7 days / BLOCK_INTERVAL" \
      --init-min-period-after-quorum "uint64(1 days / BLOCK_INTERVAL)" \
      --init-minimal-delay "24 hours" \
      --max-elected-mini-validators 50
```
If you ever need to regenerate the genesis, but the generate script left your repository in the dirty state, checkout the contract directory:
```bash
git checkout contracts/
```
6. Newly generated genesis file would be located at `./genesis.json`

## Running validators

0. Fetch the genesis file to your validator directory location
1. Get the `config.toml` for your validators (refer to `config-val.toml` in the repository)
2. Populate the validators configuration using `geth init-network`
```bash
./geth init-network --init.dir <validators_datadirs> --init.size 3 --config config.toml --init.ips '<val-ip1>,<val-ip2>' --init.p2p-port '<port1>,<port2>' genesis.json
```
The command will take the config file as template and populate the configuration for multiple nodes with `node0`, `node1`... directories, and it will set the bootnodes inside the config files for each node
3. Initialize the validators data directories using the genesis file
```bash
./geth init --state.scheme path --db.engine pebble --datadir ${DATADIR} genesis.json > ${DATADIR}/init.log 2>&1
```
4. Run the validators nodes, it's better to specify
```bash
nohup ./geth --datadir ${DATADIR} --config ${DATADIR}/config.toml \
    --password ./pass --blspassword ${PWD}/pass \
    --miner.etherbase ${CONSENSUS_ADDR} --unlock ${CONSENSUS_ADDR} \
    --mine --vote --monitor.maliciousvote \
    > ${DATADIR}/node.log 2>&1 &
```
5. Refer to the `${DATADIR}/bsc.log` and `${DATADIR}/node.log` for node logs
6. After about a minute of nodes running, register the validators in the stakehub using the `create-validator` program from `deploy-scripts` repository (need to build it beforehand):
```bash
../deploy-scripts/create-validator/create-validator --consensus-key-dir ${DATADIR} --vote-key-dir ${DATADIR} --password-path ${PWD}/pass --amount 2001 --validator-desc "InitVal1" --use-separate-keys --rpc-url http://127.0.0.1:8545
```
The script should print `tx status: 1` if transaction was successful.

## Running mini validators

0. Generate mini validator address using any method
```bash
# set separate DATADIR for each validator
export DATADIR="./mini0"
# create password file with at least 10 characters
echo "mysecretpassword" > pass
# generate consensus account
./geth account new --password pass --datadir ${DATADIR}
# generate operator account
./geth account new --password pass --datadir ${DATADIR}
# Lookup account addresses
./geth account list --datadir ${DATADIR}
```
1. Go to `deploy-scripts/node-ops` and fill the `minivals.json` file with consensus and operator addresses of the mini validator
2. Get the genesis and config for a mini validator node, the config should contain the boot nodes list
3. Initialize and run the geth node configured as a mini validator
```bash
./geth init --state.scheme path --db.engine pebble --datadir ${DATADIR} genesis.json > ${DATADIR}/init.log 2>&1
nohup ./geth --datadir ${DATADIR} --config ${DATADIR}/config.toml \
    --password ./pass \
    --miner.etherbase ${CONSENSUS_ADDR} --unlock ${CONSENSUS_ADDR} \
    --minivalidator \
    > ${DATADIR}/node.log 2>&1 &
```
4. After confirming that the node is running, register new mini validator in the smart contract by calling the `createMiniValidator` function in the `MiniValidators` contract. Make sure operator address have enough ether for stake and for gas (at least 2001 ether). Also note, that mini validator must be whitelisted to get elected into the active set (`addToMiniValidatorWhitelist` function in the `MiniValidators` contract).
