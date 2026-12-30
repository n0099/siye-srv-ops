import { privateKeyToAccount } from "viem/accounts";
import { wrapFetchWithPayment, x402HTTPClient } from "@x402/fetch";
import { x402Client } from "@x402/core/client";
import { ExactEvmScheme } from "@x402/evm/exact/client";
import { getRequiredEnv } from './common.ts';

const signer = privateKeyToAccount(getRequiredEnv('PAYER_ADDRESS_PRIVATE_KEY') as `0x${string}`);

// https://docs.x402.org/getting-started/quickstart-for-buyers#3-make-paid-requests-automatically
const client = new x402Client();
client.register(`eip155:${getRequiredEnv('CHAIN_ID_EIP_155')}`, new ExactEvmScheme(signer));

const fetchWithPayment = wrapFetchWithPayment(fetch, client);
const httpClient = new x402HTTPClient(client);

const response = await fetchWithPayment(getRequiredEnv('TEST_URL'));

const result = await httpClient.processResponse(response);
console.log(result);
