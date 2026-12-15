package studio;

import com.badlogic.ashley.core.Component;
import com.badlogic.ashley.core.Engine;
import com.badlogic.ashley.core.Entity;
import com.badlogic.ashley.core.Family;
import com.badlogic.ashley.systems.IteratingSystem;
import com.badlogic.gdx.ApplicationAdapter;
import com.badlogic.gdx.Gdx;
import com.badlogic.gdx.InputMultiplexer;
import com.badlogic.gdx.backends.lwjgl3.Lwjgl3Application;
import com.badlogic.gdx.backends.lwjgl3.Lwjgl3ApplicationConfiguration;
import com.badlogic.gdx.graphics.Pixmap;
import com.badlogic.gdx.graphics.Texture;
import com.badlogic.gdx.math.Vector2;
import com.badlogic.gdx.physics.box2d.Body;
import com.badlogic.gdx.physics.box2d.BodyDef;
import com.badlogic.gdx.physics.box2d.Box2D;
import com.badlogic.gdx.physics.box2d.World;
import com.badlogic.gdx.scenes.scene2d.Stage;
import com.badlogic.gdx.scenes.scene2d.ui.Image;
import com.badlogic.gdx.scenes.scene2d.ui.Table;
import com.badlogic.gdx.utils.GdxNativesLoader;
import com.badlogic.gdx.utils.ScreenUtils;
import com.badlogic.gdx.utils.viewport.ScreenViewport;

public final class LibgdxRuntimeSmoke extends ApplicationAdapter {
    private Stage stage;
    private Texture texture;
    private int frames;

    public static final class Ticks implements Component {
        private int count;
    }

    public static void main(String[] arguments) {
        verifyCore();
        if (arguments.length == 1 && arguments[0].equals("--core-only")) {
            return;
        }

        Lwjgl3ApplicationConfiguration configuration = new Lwjgl3ApplicationConfiguration();
        configuration.setTitle("Agentic Dev Studio libGDX smoke");
        configuration.setWindowedMode(160, 120);
        configuration.setBackBufferConfig(8, 8, 8, 8, 0, 0, 0);
        configuration.disableAudio(true);
        new Lwjgl3Application(new LibgdxRuntimeSmoke(), configuration);
    }

    private static void verifyCore() {
        Engine engine = new Engine();
        Entity entity = new Entity();
        Ticks ticks = new Ticks();
        entity.add(ticks);
        engine.addEntity(entity);
        engine.addSystem(new IteratingSystem(Family.all(Ticks.class).get()) {
            @Override
            protected void processEntity(Entity current, float deltaTime) {
                current.getComponent(Ticks.class).count++;
            }
        });
        engine.update(1f / 60f);
        if (ticks.count != 1) {
            throw new IllegalStateException("Ashley did not advance the entity");
        }

        GdxNativesLoader.load();
        Box2D.init();
        World world = new World(new Vector2(0f, -10f), true);
        try {
            BodyDef definition = new BodyDef();
            definition.type = BodyDef.BodyType.DynamicBody;
            Body body = world.createBody(definition);
            world.step(1f / 60f, 6, 2);
            if (body.getPosition().y >= 0f) {
                throw new IllegalStateException("Box2D did not advance the body");
            }
        } finally {
            world.dispose();
        }
        System.out.println("LIBGDX CORE OK: Ashley update and native Box2D step");
    }

    @Override
    public void create() {
        Pixmap pixels = new Pixmap(1, 1, Pixmap.Format.RGBA8888);
        try {
            pixels.setColor(1f, 0f, 0f, 1f);
            pixels.fill();
            texture = new Texture(pixels);
        } finally {
            pixels.dispose();
        }

        stage = new Stage(new ScreenViewport());
        Table table = new Table();
        table.setFillParent(true);
        table.add(new Image(texture)).size(32);
        stage.addActor(table);
        Gdx.input.setInputProcessor(new InputMultiplexer(stage));
    }

    @Override
    public void resize(int width, int height) {
        stage.getViewport().update(width, height, true);
    }

    @Override
    public void render() {
        ScreenUtils.clear(0f, 0f, 0f, 1f);
        stage.act();
        stage.draw();
        if (++frames == 3) {
            int x = Gdx.graphics.getBackBufferWidth() / 2;
            int y = Gdx.graphics.getBackBufferHeight() / 2;
            byte[] pixel = ScreenUtils.getFrameBufferPixels(x, y, 1, 1, false);
            if ((pixel[0] & 0xff) < 200 || (pixel[1] & 0xff) > 30 || (pixel[2] & 0xff) > 30) {
                throw new IllegalStateException("Expected the red Scene2D image in the framebuffer");
            }
            System.out.println("LIBGDX DESKTOP OK: LWJGL3 window rendered the Scene2D image");
            Gdx.app.exit();
        }
    }

    @Override
    public void dispose() {
        stage.dispose();
        texture.dispose();
    }
}
