# The Warehouse website

This folder holds the source for [The Warehouse](https://rwarehouse.netlify.app):
the Quarto site, the weekly data pipeline and the serverless functions.

See the [main README](../README.md) for what The Warehouse does and how to use
it, and its [Development](../README.md#development) section for how to run
the site, update the data and run the tests.

Quick start, from this folder:

```bash
(cd netlify/functions && npm install)
quarto preview
```
