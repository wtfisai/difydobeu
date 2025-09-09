import yaml
import unittest

class TestGitlabStack(unittest.TestCase):
    """
    Test suite for the GitLab stack configuration.
    """
    def setUp(self):
        """
        Load the GitLab stack configuration before each test.
        """
        with open('stacks/gitlab-ce.yml', 'r') as f:
            self.config = yaml.safe_load(f)

    def test_gitlab_runner_configuration(self):
        """
        Tests that the GitLab Runner is correctly configured.
        """
        self.assertIn('gitlab-runner', self.config['services'])
        runner_service = self.config['services']['gitlab-runner']

        self.assertIn('environment', runner_service)
        env_vars = {}
        if isinstance(runner_service['environment'], list):
            for item in runner_service['environment']:
                if '=' in item:
                    key, value = item.split('=', 1)
                    env_vars[key] = value
        else:
            env_vars = runner_service['environment']

        # 1. Test that CI_SERVER_URL uses the GITLAB_HOSTNAME variable
        self.assertIn('CI_SERVER_URL', env_vars)
        self.assertEqual(env_vars['CI_SERVER_URL'], 'https://${GITLAB_HOSTNAME:-gitlab.local}')

        # 2. Test that the runner depends on the gitlab service
        self.assertIn('depends_on', runner_service)
        self.assertIn('gitlab', runner_service['depends_on'])

if __name__ == '__main__':
    unittest.main()
