import { privateKeyToAccount } from "viem/accounts";
import * as chains from "viem/chains";
import { createWalletClient, extractChain, http, publicActions } from "viem";
import { toFacilitatorEvmSigner } from "@x402/evm";
import { x402Facilitator } from '@x402/core/facilitator';
import { registerExactEvmScheme } from '@x402/evm/exact/facilitator';
import type { PaymentPayload, PaymentRequirements } from '@x402/core/types/payments'
import express from 'express';
import type { Request, Response } from 'express';
import { getRequiredEnv } from './common.ts';

const evmAccount = privateKeyToAccount(getRequiredEnv('FACILITATOR_ADDRESS_PRIVATE_KEY') as `0x${string}`);
console.log('faciliator address:', evmAccount.address);
const payTo = getRequiredEnv('PAY_TO_ADDRESS');
console.log('pay to address:', payTo);

const chain = extractChain({ // https://github.com/wevm/viem/discussions/418
    chains: Object.values(chains),
    id: parseInt(getRequiredEnv('CHAIN_ID_EIP_155'))
});
// https://github.com/x402-foundation/x402/blob/13928348ec0bfde106662df009dd30769cf3f039/examples/typescript/servers/self-facilitation/index.ts#L22
const viemClient = createWalletClient({
    account: evmAccount,
    chain,
    transport: http(),
}).extend(publicActions);

const evmSigner = toFacilitatorEvmSigner({
    address: evmAccount.address,
    getCode: viemClient.getCode,
    readContract: viemClient.readContract,
    verifyTypedData: viemClient.verifyTypedData,
    writeContract: viemClient.writeContract,
    sendTransaction: viemClient.sendTransaction,
    waitForTransactionReceipt: viemClient.waitForTransactionReceipt,
});

const facilitator = new x402Facilitator();
const network = `eip155:${chain.id}`;

registerExactEvmScheme(facilitator, {
    signer: evmSigner,
    networks: [network],
});

const requirements: PaymentRequirements = {
    scheme: 'exact',
    network,
    asset: getRequiredEnv('TOKEN_ERC_20'),
    amount: getRequiredEnv('TOKEN_AMOUNT'),
    payTo,
    maxTimeoutSeconds: '30',
    extra: { name: getRequiredEnv('TOKEN_NAME_EIP_712'), version: '2' }
};
console.log('requirements:', requirements);

const app = express();
app.use(express.json());
app.use((err, req, res, next) => {
    console.error('error', err);
    res.status(500).send({ error: err });
});
const postJSONEndpoint = (url: string, cb: Promise<(req: Request, res: Response) => void>) =>
    app.post(url, async (req, res, next) => {
        res.format({
            async json() {
                const contentType = req.is('json');
                if (contentType === null) {
                    res.status(411).end(); // 411 Length Required
                    return;
                }
                if (contentType === false) {
                    res.status(415).end(); // https://stackoverflow.com/questions/19417553/what-if-any-http-status-code-is-returned-when-a-mime-type-is-missing
                    return;
                }
                console.log('request:', { url: req.path, header: req.headers, body: req.body });
                try {
                    await cb(req, res);
                } catch (e: unknown) {
                    next(e); // https://github.com/expressjs/express/issues/2016
                }
                console.log('response:', { header: res.getHeaders() });
            },
            default() {
                res.status(406).type('json').end();
            }
        });
    });
postJSONEndpoint('/verify', async (req, res) => {
    const result = await facilitator.verify(req.body.paymentPayload, requirements);
    console.log('verify:', result);
    res.json(result);
});
postJSONEndpoint('/settle', async (req, res) => {
    const result = await facilitator.settle(req.body.paymentPayload, requirements);
    console.log('settle:', result);
    res.json(result);
});

const host = getRequiredEnv('LISTEN_HOST');
const port = getRequiredEnv('LISTEN_PORT');
app.listen(port, host, error => {
    if (error) {
        console.error('failed to listen:', error);
        process.exit(1);
    }
    console.log(`listening on ${host}:${port}`);
});
