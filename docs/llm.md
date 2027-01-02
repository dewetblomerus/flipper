# LLM calls

```mermaid
flowchart TD
    photo([Photo uploaded]) --> note["Read sticky note<br/>Haiku 5.5 · that photo"]
    note -->|grouped into a draft| title["Write title<br/>Sonnet 5.6 · up to 24 photos"]
    title --> describe["Describe and guess categories<br/>Sonnet 5.6 · first photo"]
    describe -->|Nifty category search| pick["Pick categories<br/>Haiku 5.5 · first photo"]
    pick -->|Nifty fields and sizes| fill["Fill required fields<br/>Sonnet 5.6 · all item photos"]
    change([Person changes the description]) --> personalize["Personalize<br/>Sonnet 5.6 · first photo"]
    recategorize([Person changes a category]) --> fill
```
