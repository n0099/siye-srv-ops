import { inspect } from 'node:util';

inspect.defaultOptions.depth = Infinity;

export const getRequiredEnv = (name: string) => {
    const value = process.env[name];
    if (value === undefined)
        throw new Error(`Environment variable ${name} not set.`);
    return value;
};
