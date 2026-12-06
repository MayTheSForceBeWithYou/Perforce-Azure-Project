// Job DSL: the one build job. JCasC runs this at every start, so the job's configuration
// lives here, not in the UI. The pipeline itself is game/Jenkinsfile, which is stored in
// Perforce with the game (//game/main/Jenkinsfile) and read from there at each build.
pipelineJob('lantern-keeper') {
    description('Builds Lantern Keeper from //game/main: sync a changelist, build, test, package, publish.')
    logRotator { numToKeep(30) }
    parameters {
        stringParam('CHANGELIST', '', 'Changelist to build. Empty = the latest submitted change.')
        stringParam('AGENT_LABEL', 'linux', 'Where to build: linux, or windows if the Windows agent exists.')
    }
    properties {
        disableConcurrentBuilds()
        pipelineTriggers {
            // Builds start when the P4 change-commit trigger calls /p4/change (notify-jenkins.sh).
            triggers { p4Trigger() }
        }
    }
    definition {
        cpsScm {
            scm {
                perforce {
                    credential('p4-svc-jenkins')
                    browser {}   // no change browser (Swarm/P4Web) in this lab
                    workspace {
                        manualSpec {
                            name('jenkins-pipeline-${NODE_NAME}-${JOB_NAME}')
                            charset('none')   // the server isn't in Unicode mode
                            pinHost(false)
                            cleanup(false)
                            spec {
                                streamName('//game/main')
                                line('UNIX')
                                allwrite(false)
                                clobber(true)
                                compress(false)
                                locked(false)
                                modtime(false)
                                rmdir(true)
                                view('')
                                changeView('')
                                limitView('')
                                serverID('')
                                type('WRITABLE')
                                backup(true)
                                streamAtChange('')
                            }
                        }
                    }
                    populate {
                        previewOnly { quiet(true); pin('') }   // only reads the Jenkinsfile
                    }
                }
            }
            scriptPath('Jenkinsfile')
            lightweight(true)
        }
    }
}
