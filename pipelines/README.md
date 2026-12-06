# Pipelines

The build pipeline lives with the code it builds, so it's versioned in Perforce like everything else:

| What | Where | Stored in Perforce as |
|---|---|---|
| The pipeline (sync a changelist, build, test, package, publish) | [`game/Jenkinsfile`](../game/Jenkinsfile) | `//game/main/Jenkinsfile` |
| The Jenkins job that runs it (parameters, P4 trigger, where to read the Jenkinsfile) | [`config/jenkins/jobs/lantern-keeper.groovy`](../config/jenkins/jobs/lantern-keeper.groovy) | not in Perforce: applied by JCasC at every Jenkins start |
| How a submit starts a build | [`config/p4/triggers/notify-jenkins.sh`](../config/p4/triggers/notify-jenkins.sh) | runs on the P4 server |

A change to the pipeline is a submitted changelist: the next build reads the new `Jenkinsfile` from Perforce.
