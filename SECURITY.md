# Security policy

Report a vulnerability privately: open this repository's **Security** tab and choose **Report a vulnerability**. Please do not open a public issue. Reports are acknowledged within seven days; the aim is a fix or a documented mitigation within ninety.

In scope: the engine, the plugin protocol and every plugin here. MutantKit runs a project's own build and test commands and starts plugin programs, so anything that lets a configuration file, a plugin message or a report run code or write outside the scratch folder it was given is a vulnerability. A problem in the compiler or runtime goes to [osprey's security policy](https://github.com/Nimblesite/osprey/blob/main/SECURITY.md).
