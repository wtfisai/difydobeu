import yaml
import unittest

class TestGitlabStack(unittest.TestCase):
    """
    Test suite for the GitLab stack configuration.
    """
    def test_gitlab_runner_url(self):
        """
        Tests that the GitLab Runner is configured with the correct CI_SERVER_URL.
        """
        with open('stacks/gitlab-ce.yml', 'r') as f:
            config = yaml.safe_load(f)

        runner_service = config['services']['gitlab-runner']
        ci_server_url_found = False
        for env_var in runner_service['environment']:
            if env_var.startswith('CI_SERVER_URL='):
                ci_server_url_found = True
                self.assertEqual(env_var, 'CI_SERVER_URL=https://gitlab.local')
                break

        if not ci_server_url_found:
            self.fail("CI_SERVER_URL not found in gitlab-runner environment variables")

if __name__ == '__main__':
    unittest.main()
