# General rules: 
- always familiarize yourself with the README
- keep responses concise
- keep .md files simple, no heavy markdown use(tables, etc)
    - just the basics(eg. heading, text styling, bullet points, numbered lists, stuff humans type easily)
- `MAINTENENCE.md` must ALWAYS be kept up to date as a log for all maintenance needed over time for this project. 
    - a log for weekly, monthly, and yearly check is maintained
    - the current version for a resource is tracked, plus the time is was configured, and the deadline to check for updates, as well as a runbook on how to update
- When writing documentation, don't reference conversation, or justify reasoning based on previous approaches. Only declarative: "this is <x>, it's like this because of <y>"
    - Only include justifications when they are fundamental limitations or decisions made

# project specific:
- assume an environment var exists called LAB_BSTN_IP which contains the public IP of the bastion server
- keep code comments concise. don't add multi-line comments above all resources explaining what they are. only specific code comments where something needs to be noted
    - never reference old code or things that have been removed("")
- try to keep to existing patterns as much as possible
- minimize the amount of terraform files per stack. There should be a `main.tf`, where providers are set. Resources should be kept under this except for when there is a good reason to split the resource into it's own file. 
- all features should be built keeping in mind that the entire stack must be buildable from scratch, with as little manual intervention as possible