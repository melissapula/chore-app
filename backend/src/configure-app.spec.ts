import { Body, Controller, INestApplication, Post } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import type { App } from 'supertest/types';
import { configureApp } from './configure-app';

@Controller('echo')
class EchoController {
    @Post()
    echo(@Body() body: unknown): unknown {
        return body;
    }
}

@Controller('boom')
class BoomController {
    @Post()
    boom(): never {
        throw new Error('secret internal detail');
    }
}

describe('configureApp request pipeline', () => {
    let app: INestApplication<App>;

    beforeAll(async () => {
        const moduleRef = await Test.createTestingModule({
            controllers: [EchoController, BoomController],
        }).compile();
        app = moduleRef.createNestApplication({
            bodyParser: false,
            logger: false,
        });
        configureApp(app);
        await app.init();
    });

    afterAll(async () => {
        await app.close();
    });

    it('answers 413 when the JSON body is over the size limit', async () => {
        const tooBig = { blob: 'x'.repeat(3 * 1024 * 1024) };

        const res = await request(app.getHttpServer())
            .post('/echo')
            .send(tooBig)
            .expect(413);

        expect(res.body).toEqual({
            statusCode: 413,
            message: 'request entity too large',
        });
    });

    it('answers 400 when the JSON body is malformed', async () => {
        await request(app.getHttpServer())
            .post('/echo')
            .set('Content-Type', 'application/json')
            .send('{"title": ')
            .expect(400);
    });

    it('still answers a generic 500 for an unexpected error', async () => {
        const res = await request(app.getHttpServer())
            .post('/boom')
            .expect(500);

        expect(res.body).toEqual({
            statusCode: 500,
            message: 'Something went wrong',
        });
    });

    it('accepts a JSON body under the limit', async () => {
        await request(app.getHttpServer())
            .post('/echo')
            .send({ title: 'Feed the cat' })
            .expect(201, { title: 'Feed the cat' });
    });
});
